// The calls of json-c that chiaki-ng's holepunch.c makes, and nothing else. What stands behind them is src/Online/Json.m.
#pragma once

#include "json_object.h"

typedef struct json_tokener json_tokener;

json_tokener *json_tokener_new(void);
void json_tokener_free(json_tokener *t);
json_object *json_tokener_parse_ex(json_tokener *t, const char *text, int length);
json_object *json_tokener_parse(const char *text);
