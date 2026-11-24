#pragma once

#include "games.h"

// Writes the row's frame rate into the game's saved settings. Does nothing if the row is off
// or the game hasn't saved any settings yet.
void fps_apply(const game_info *game);
