#pragma once

// Logs to %LOCALAPPDATA%\NotHoyo\nothoyo.log. The tag tells the launcher's lines from the hook's.
void log_init(const char *tag);
void log_msg(const char *fmt, ...);
