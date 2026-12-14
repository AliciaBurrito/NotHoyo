#pragma once

// HoYoverse's analytics servers, global then China, blocked in every game's processes.
static const char *const BLOCKED_HOSTS[] = {
    "log-upload-os.hoyoverse.com",
    "sg-public-data-api.hoyoverse.com",
    "overseauspider.yuanshen.com",
    "log-upload.mihoyo.com",
    "public-data-api.mihoyo.com",
    "uspider.yuanshen.com",
    0,
};

// Star Rail's dispatch servers, blocked only for the game's first request to them. That stops a
// crash at launch in Rosetta, and the game's later requests still get through.
static const char *const FIRST_REQUEST_HOSTS[] = {
    "globaldp-prod-os01.starrails.com",
    "globaldp-prod-cn01.bhsr.com",
    0,
};
