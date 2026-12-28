// The calls of json-c that chiaki-ng's holepunch.c makes, and nothing else. What stands behind them is src/Online/Json.m.
#pragma once

#include "json_object.h"

int json_pointer_get(json_object *o, const char *path, json_object **found);
