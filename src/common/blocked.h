#pragma once

// HoYoverse's analytics servers, global then China, blocked in every game's processes.
// Blocking Star Rail's dispatch servers stops a crash at launch in Rosetta, and logins still work.
static const char *const BLOCKED_HOSTS[] = {
    "log-upload-os.hoyoverse.com",
    "sg-public-data-api.hoyoverse.com",
    "overseauspider.yuanshen.com",
    "log-upload.mihoyo.com",
    "public-data-api.mihoyo.com",
    "uspider.yuanshen.com",
    "globaldp-prod-os01.starrails.com",
    "globaldp-prod-cn01.bhsr.com",
    0,
};
