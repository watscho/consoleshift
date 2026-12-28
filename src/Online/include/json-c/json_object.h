// The calls of json-c that chiaki-ng's holepunch.c makes, and nothing else. What stands behind them is src/Online/Json.m.
#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef enum json_type {
	json_type_null,
	json_type_boolean,
	json_type_double,
	json_type_int,
	json_type_object,
	json_type_array,
	json_type_string
} json_type;

typedef struct json_object json_object;

#define JSON_C_TO_STRING_PRETTY 2

int json_object_put(json_object *o);
int json_object_is_type(const json_object *o, json_type type);
int json_object_object_get_ex(const json_object *o, const char *key, json_object **value);
int json_object_object_length(const json_object *o);
size_t json_object_array_length(const json_object *o);
json_object *json_object_array_get_idx(const json_object *o, size_t i);
const char *json_object_get_string(json_object *o);
int32_t json_object_get_int(const json_object *o);
int64_t json_object_get_int64(const json_object *o);
const char *json_object_to_json_string_ext(json_object *o, int flags);
