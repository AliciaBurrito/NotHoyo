// Decodes a sample H.264 clip after an early flush, with and without our decoder.

#include <gst/gst.h>
#include <stdio.h>
#include <string.h>

#define FRAMES 30

typedef struct {
    GMutex lock;
    GCond cond;
    gboolean eos;
    GstCaps *caps;
    GPtrArray *bufs;
} sink_t;

static GstFlowReturn sink_chain(GstPad *pad, GstObject *parent, GstBuffer *buf) {
    sink_t *s = gst_pad_get_element_private(pad);
    (void)parent;
    g_mutex_lock(&s->lock);
    g_ptr_array_add(s->bufs, buf);
    g_mutex_unlock(&s->lock);
    return GST_FLOW_OK;
}

static gboolean sink_event(GstPad *pad, GstObject *parent, GstEvent *event) {
    sink_t *s = gst_pad_get_element_private(pad);
    (void)parent;
    g_mutex_lock(&s->lock);
    if (GST_EVENT_TYPE(event) == GST_EVENT_CAPS) {
        GstCaps *caps;
        gst_event_parse_caps(event, &caps);
        gst_caps_replace(&s->caps, caps);
    } else if (GST_EVENT_TYPE(event) == GST_EVENT_EOS) {
        s->eos = TRUE;
        g_cond_signal(&s->cond);
    }
    g_mutex_unlock(&s->lock);
    gst_event_unref(event);
    return TRUE;
}

static gboolean sink_query(GstPad *pad, GstObject *parent, GstQuery *query) {
    if (GST_QUERY_TYPE(query) == GST_QUERY_CAPS) {
        GstCaps *caps = gst_caps_from_string("video/x-raw; video/x-h264");
        gst_query_set_caps_result(query, caps);
        gst_caps_unref(caps);
        return TRUE;
    }
    return gst_pad_query_default(pad, parent, query);
}

static GstPad *make_sink(sink_t *s, GstElement *element) {
    GstPad *pad = gst_pad_new("sink", GST_PAD_SINK), *peer;
    memset(s, 0, sizeof(*s));
    g_mutex_init(&s->lock);
    g_cond_init(&s->cond);
    s->bufs = g_ptr_array_new_with_free_func((GDestroyNotify)gst_buffer_unref);
    gst_pad_set_element_private(pad, s);
    gst_pad_set_chain_function(pad, sink_chain);
    gst_pad_set_event_function(pad, sink_event);
    gst_pad_set_query_function(pad, sink_query);
    gst_pad_set_active(pad, TRUE);
    peer = gst_element_get_static_pad(element, "src");
    gst_pad_link(peer, pad);
    gst_object_unref(peer);
    return pad;
}

static GstPad *make_src(GstElement *element) {
    GstPad *pad = gst_pad_new("src", GST_PAD_SRC), *peer;
    gst_pad_set_active(pad, TRUE);
    peer = gst_element_get_static_pad(element, "sink");
    gst_pad_link(pad, peer);
    gst_object_unref(peer);
    return pad;
}

static gboolean wait_eos(sink_t *s) {
    gint64 until = g_get_monotonic_time() + 5 * G_TIME_SPAN_SECOND;
    gboolean ok = TRUE;
    g_mutex_lock(&s->lock);
    while (!s->eos && ok) ok = g_cond_wait_until(&s->cond, &s->lock, until);
    g_mutex_unlock(&s->lock);
    return ok;
}

// The sample clip as the decoders get it: one buffer per frame, with its caps. gst.h264 came from
// ffmpeg's testsrc2 at 640x360: 30 frames of libx264, Main profile, no B-frames.
static gboolean load(const char *path, GstCaps **caps, GPtrArray **bufs) {
    GstElement *pipe = gst_pipeline_new(NULL), *file = gst_element_factory_make("filesrc", NULL),
               *parse = gst_element_factory_make("h264parse", NULL),
               *filter = gst_element_factory_make("capsfilter", NULL);
    GstCaps *want;
    GstPad *sink;
    sink_t s;

    if (!file || !parse || !filter) { printf("no filesrc or h264parse in this runner\n"); return FALSE; }
    g_object_set(file, "location", path, NULL);
    want = gst_caps_from_string("video/x-h264, stream-format=avc, alignment=au, framerate=30/1");
    g_object_set(filter, "caps", want, NULL);
    gst_caps_unref(want);
    gst_bin_add_many(GST_BIN(pipe), file, parse, filter, NULL);
    gst_element_link_many(file, parse, filter, NULL);
    sink = make_sink(&s, filter);
    gst_element_set_state(pipe, GST_STATE_PLAYING);
    wait_eos(&s);
    gst_element_set_state(pipe, GST_STATE_NULL);
    *caps = s.caps;
    *bufs = s.bufs;
    gst_object_unref(sink);
    gst_object_unref(pipe);
    return *caps && (*bufs)->len == FRAMES;
}

static guint decode(const char *name, gboolean early_flush, GstCaps *caps, GPtrArray *bufs) {
    GstElement *bin = gst_bin_new(NULL), *dec = gst_element_factory_make(name, NULL);
    GstPad *src, *sink;
    GstSegment segment;
    sink_t s;
    guint got;

    if (!dec) { printf("no %s\n", name); return 0; }
    gst_bin_add(GST_BIN(bin), dec);
    src = make_src(dec);
    sink = make_sink(&s, dec);
    gst_element_set_state(bin, GST_STATE_PLAYING);
    gst_segment_init(&segment, GST_FORMAT_TIME);
    gst_pad_push_event(src, gst_event_new_stream_start("test"));
    if (early_flush) {
        gst_pad_push_event(src, gst_event_new_flush_start());
        gst_pad_push_event(src, gst_event_new_flush_stop(TRUE));
    }
    gst_pad_push_event(src, gst_event_new_caps(caps));
    gst_pad_push_event(src, gst_event_new_segment(&segment));
    for (guint i = 0; i < bufs->len; i++)
        gst_pad_push(src, gst_buffer_ref(g_ptr_array_index(bufs, i)));
    gst_pad_push_event(src, gst_event_new_eos());
    wait_eos(&s);
    got = s.bufs->len;
    gst_element_set_state(bin, GST_STATE_NULL);
    g_ptr_array_unref(s.bufs);
    gst_object_unref(src);
    gst_object_unref(sink);
    gst_object_unref(bin);
    return got;
}

static gchar *wine_pick(GstCaps *caps) {
    GList *all = gst_element_factory_list_get_elements(GST_ELEMENT_FACTORY_TYPE_DECODER, GST_RANK_MARGINAL);
    GList *fit = gst_element_factory_list_filter(all, caps, GST_PAD_SINK, FALSE);
    gchar *name;
    fit = g_list_sort(fit, gst_plugin_feature_rank_compare_func);
    name = fit ? g_strdup(gst_plugin_feature_get_name(fit->data)) : g_strdup("(none)");
    gst_plugin_feature_list_free(fit);
    gst_plugin_feature_list_free(all);
    return name;
}

static int fails;

// vtdec sometimes drops the last frame either way.
static void expect(const char *what, guint got, gboolean want_all) {
    gboolean ok = want_all ? got >= FRAMES - 1 : got == 0;
    printf("%s %s: %u of %d frames\n", ok ? "ok  " : "FAIL", what, got, FRAMES);
    if (!ok) fails++;
}

int main(int argc, char **argv) {
    GstCaps *caps;
    GPtrArray *bufs;
    gchar *pick;

    gst_init(&argc, &argv);
    printf("GStreamer %s\n", gst_version_string());
    if (argc < 2 || !load(argv[1], &caps, &bufs)) { printf("FAIL couldn't load the clip\n"); return 1; }

    pick = wine_pick(caps);
    printf("%s Wine picks %s\n", strcmp(pick, "nothoyoh264dec") ? "FAIL" : "ok  ", pick);
    if (strcmp(pick, "nothoyoh264dec")) fails++;
    g_free(pick);

    expect("vtdec_hw, no flush", decode("vtdec_hw", FALSE, caps, bufs), TRUE);
    // Fails once the runner's GStreamer has the upstream fix.
    expect("vtdec_hw, early flush (the bug)", decode("vtdec_hw", TRUE, caps, bufs), FALSE);
    expect("nothoyoh264dec, no flush", decode("nothoyoh264dec", FALSE, caps, bufs), TRUE);
    expect("nothoyoh264dec, early flush", decode("nothoyoh264dec", TRUE, caps, bufs), TRUE);
    return fails ? 1 : 0;
}
