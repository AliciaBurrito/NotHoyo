// Keeps the flush CRIWARE sends before any video away from vtdec, which never recovers from it.

#include <gst/gst.h>
#include <string.h>

GST_DEBUG_CATEGORY_STATIC(nh_debug);
#define GST_CAT_DEFAULT nh_debug

typedef struct {
    GstBin parent;
    GstElement *dec;
    GstPad *src;
    gint has_format;
} NhDec;

typedef struct {
    GstBinClass parent;
} NhDecClass;

G_DEFINE_TYPE(NhDec, nh_dec, GST_TYPE_BIN)

static GstStaticPadTemplate sink_template = GST_STATIC_PAD_TEMPLATE("sink", GST_PAD_SINK,
    GST_PAD_ALWAYS, GST_STATIC_CAPS("video/x-h264, stream-format=(string)avc, alignment=(string)au"));
static GstStaticPadTemplate src_template = GST_STATIC_PAD_TEMPLATE("src", GST_PAD_SRC,
    GST_PAD_ALWAYS, GST_STATIC_CAPS("video/x-raw(ANY)"));

#define NAME "nothoyoh264dec"

// Whatever Wine would pick without us.
static GstElement *make_inner(void) {
    GstCaps *caps = gst_static_pad_template_get_caps(&sink_template);
    GList *all = gst_element_factory_list_get_elements(GST_ELEMENT_FACTORY_TYPE_DECODER, GST_RANK_MARGINAL);
    GList *fit = gst_element_factory_list_filter(all, caps, GST_PAD_SINK, FALSE);
    GstElement *dec = NULL;

    fit = g_list_sort(fit, gst_plugin_feature_rank_compare_func);
    for (GList *l = fit; l && !dec; l = l->next)
        if (strcmp(gst_plugin_feature_get_name(l->data), NAME) != 0)
            dec = gst_element_factory_create(l->data, NULL);
    gst_plugin_feature_list_free(fit);
    gst_plugin_feature_list_free(all);
    gst_caps_unref(caps);
    return dec;
}

static GstPadProbeReturn on_event(GstPad *pad, GstPadProbeInfo *info, gpointer data) {
    NhDec *self = data;
    GstEvent *event = GST_PAD_PROBE_INFO_EVENT(info);
    (void)pad;

    switch (GST_EVENT_TYPE(event)) {
    case GST_EVENT_CAPS:
        g_atomic_int_set(&self->has_format, 1);
        break;
    case GST_EVENT_FLUSH_START:
    case GST_EVENT_FLUSH_STOP:
        if (g_atomic_int_get(&self->has_format)) break;
        GST_DEBUG_OBJECT(self, "keeping %s from the decoder, it has no format yet",
            GST_EVENT_TYPE_NAME(event));
        gst_pad_push_event(self->src, gst_event_ref(event));
        return GST_PAD_PROBE_DROP;
    default:
        break;
    }
    return GST_PAD_PROBE_OK;
}

static GstStateChangeReturn nh_dec_change_state(GstElement *element, GstStateChange transition) {
    NhDec *self = (NhDec *)element;
    GstStateChangeReturn ret;

    if (transition == GST_STATE_CHANGE_NULL_TO_READY && !self->dec) {
        GST_ERROR_OBJECT(self, "no other H.264 decoder to wrap");
        return GST_STATE_CHANGE_FAILURE;
    }
    ret = GST_ELEMENT_CLASS(nh_dec_parent_class)->change_state(element, transition);
    if (transition == GST_STATE_CHANGE_PAUSED_TO_READY)
        g_atomic_int_set(&self->has_format, 0);
    return ret;
}

static void nh_dec_init(NhDec *self) {
    GstPad *target, *sink;

    if (!(self->dec = make_inner())) return;
    GST_INFO_OBJECT(self, "wrapping %s", GST_OBJECT_NAME(gst_element_get_factory(self->dec)));
    gst_bin_add(GST_BIN(self), self->dec);

    target = gst_element_get_static_pad(self->dec, "sink");
    sink = gst_ghost_pad_new_from_template("sink", target, gst_static_pad_template_get(&sink_template));
    gst_pad_add_probe(target, GST_PAD_PROBE_TYPE_EVENT_DOWNSTREAM | GST_PAD_PROBE_TYPE_EVENT_FLUSH,
        on_event, self, NULL);
    gst_object_unref(target);
    gst_element_add_pad(GST_ELEMENT(self), sink);

    target = gst_element_get_static_pad(self->dec, "src");
    self->src = gst_ghost_pad_new_from_template("src", target, gst_static_pad_template_get(&src_template));
    gst_object_unref(target);
    gst_element_add_pad(GST_ELEMENT(self), self->src);
}

static void nh_dec_class_init(NhDecClass *klass) {
    GstElementClass *element_class = GST_ELEMENT_CLASS(klass);

    element_class->change_state = nh_dec_change_state;
    gst_element_class_add_static_pad_template(element_class, &sink_template);
    gst_element_class_add_static_pad_template(element_class, &src_template);
    gst_element_class_set_static_metadata(element_class, "NotHoyo H.264 decoder",
        "Codec/Decoder/Video/Hardware",
        "The usual H.264 decoder, without the stuck flush before the first format",
        "NotHoyo");
}

static gboolean plugin_init(GstPlugin *plugin) {
    GST_DEBUG_CATEGORY_INIT(nh_debug, "nothoyo", 0, "NotHoyo");
    // Other plugins may not be loaded yet, so the decoder to wrap is picked later.
    return gst_element_register(plugin, NAME, GST_RANK_PRIMARY + 2, nh_dec_get_type());
}

// Asks for 1.20 so older runners load it too.
GST_PLUGIN_EXPORT const GstPluginDesc gst_plugin_desc = {
    1, 20, "nothoyo", "Fixes black H.264 cutscenes on VideoToolbox", plugin_init,
    NH_VERSION, "LGPL", "nothoyo", "NotHoyo", "NotHoyo", NULL, GST_PADDING_INIT
};
