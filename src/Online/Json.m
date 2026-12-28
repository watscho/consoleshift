// The calls of json-c that chiaki-ng's internet part makes. NSJSONSerialization reads the text. What it found is kept in plain C structs,
// because the library passes pointers around and frees them itself.
#import <Foundation/Foundation.h>
#include <json-c/json_object.h>
#include <json-c/json_pointer.h>
#include <json-c/json_tokener.h>

struct json_object {
	json_type type;
	char *text; // of a string or a number
	size_t count;
	char **names; // of an object
	json_object **items;
};
struct json_tokener {
	char *kept; // the beginning of a text whose end has not come yet
	size_t length;
};
enum { MOST = 4 << 20 }; // no message of Sony comes near it

static json_object *make(id from) {
	json_object *o = calloc(1, sizeof(*o));
	if (!o) return NULL;
	if ([from isKindOfClass:NSDictionary.class] || [from isKindOfClass:NSArray.class]) {
		BOOL named = [from isKindOfClass:NSDictionary.class];
		o->type = named ? json_type_object : json_type_array;
		o->items = calloc([from count] + 1, sizeof(*o->items));
		if (named) o->names = calloc([from count] + 1, sizeof(*o->names));
		if (!o->items || (named && !o->names)) return o;
		for (id x in from) {
			if (named) o->names[o->count] = strdup([x UTF8String] ?: "");
			o->items[o->count++] = make(named ? from[x] : x);
		}
	} else if ([from isKindOfClass:NSString.class]) {
		o->type = json_type_string;
		o->text = strdup([from UTF8String] ?: "");
	} else if ([from isKindOfClass:NSNumber.class]) {
		BOOL yesNo = CFGetTypeID((__bridge CFTypeRef)from) == CFBooleanGetTypeID();
		o->type = yesNo ? json_type_boolean : CFNumberIsFloatType((__bridge CFNumberRef)from) ? json_type_double : json_type_int;
		o->text = strdup(yesNo ? ([from boolValue] ? "true" : "false") : [from stringValue].UTF8String);
	}
	return o;
}

int json_object_put(json_object *o) {
	if (!o) return 0;
	for (size_t i = 0; i < o->count; i++) {
		if (o->names) free(o->names[i]);
		json_object_put(o->items[i]);
	}
	free(o->names);
	free(o->items);
	free(o->text);
	free(o);
	return 1;
}

int json_object_is_type(const json_object *o, json_type type) { return o ? o->type == type : type == json_type_null; }

int json_object_object_get_ex(const json_object *o, const char *key, json_object **value) {
	if (value) *value = NULL;
	for (size_t i = 0; o && o->names && i < o->count; i++) {
		if (!o->names[i] || strcmp(o->names[i], key)) continue;
		if (value) *value = o->items[i];
		return 1;
	}
	return 0;
}

int json_object_object_length(const json_object *o) { return o && o->type == json_type_object ? (int)o->count : 0; }

size_t json_object_array_length(const json_object *o) { return o && o->type == json_type_array ? o->count : 0; }

json_object *json_object_array_get_idx(const json_object *o, size_t i) { return i < json_object_array_length(o) ? o->items[i] : NULL; }

const char *json_object_get_string(json_object *o) { return o ? o->text ?: "" : NULL; }

int64_t json_object_get_int64(const json_object *o) {
	// The number of an account can take all 64 bits, and it comes as a number or as a text
	if (!o || !o->text) return 0;
	return o->text[0] == '-' ? strtoll(o->text, NULL, 10) : (int64_t)strtoull(o->text, NULL, 10);
}

int32_t json_object_get_int(const json_object *o) { return (int32_t)MAX(INT32_MIN, MIN(INT32_MAX, json_object_get_int64(o))); }

// The library asks for the text only to write it into its log, some of it as a format. It holds keys and the number of the account.
const char *json_object_to_json_string_ext(json_object *o, int flags) { return "(left out)"; }

int json_pointer_get(json_object *o, const char *path, json_object **found) {
	if (found) *found = NULL;
	NSArray<NSString *> *steps = [@(path) componentsSeparatedByString:@"/"];
	for (NSUInteger i = 1; i < steps.count; i++) {
		if (o && o->type == json_type_array)
			o = json_object_array_get_idx(o, (size_t)steps[i].integerValue);
		else
			json_object_object_get_ex(o, steps[i].UTF8String, &o);
		if (!o) return -1;
	}
	if (found) *found = o;
	return 0;
}

// Where the first whole object or list ends, 0 while its end is missing. What follows does not matter, as with json-c.
static size_t ends(const char *text, size_t length) {
	int depth = 0;
	BOOL quoted = NO;
	for (size_t i = 0; i < length; i++) {
		char c = text[i];
		if (quoted) {
			if (c == '\\')
				i++;
			else if (c == '"')
				quoted = NO;
		} else if (c == '"') {
			quoted = YES;
		} else if (c == '{' || c == '[') {
			depth++;
		} else if (c == '}' || c == ']') {
			if (--depth <= 0) return i + 1;
		}
	}
	return 0;
}

static json_object *parse(const char *text, size_t length) {
	@autoreleasepool {
		NSData *data = [NSData dataWithBytes:text length:length];
		id found = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
		// json-c lets small mistakes pass, such as a comma too many
		if (!found) found = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingJSON5Allowed error:nil];
		return found ? make(found) : NULL;
	}
}

json_tokener *json_tokener_new(void) { return calloc(1, sizeof(json_tokener)); }

void json_tokener_free(json_tokener *t) {
	if (t) free(t->kept);
	free(t);
}

json_object *json_tokener_parse_ex(json_tokener *t, const char *text, int length) {
	if (!t || !text) return NULL;
	size_t more = length < 0 ? strlen(text) : (size_t)length;
	char *all = more < MOST && t->length < MOST ? malloc(t->length + more + 1) : NULL;
	if (!all) return NULL;
	if (t->length) memcpy(all, t->kept, t->length);
	memcpy(all + t->length, text, more);
	size_t whole = t->length + more, end = ends(all, whole);
	json_object *o = end ? parse(all, end) : NULL;
	// What was kept may be the beginning of a text that never ended. Then the new one stands for itself.
	if (!o && t->length && (end = ends(text, more))) o = parse(text, end);
	free(t->kept);
	t->kept = o || end ? NULL : all;
	t->length = t->kept ? whole : 0;
	if (!t->kept) free(all);
	return o;
}

json_object *json_tokener_parse(const char *text) {
	size_t end = text ? ends(text, strlen(text)) : 0;
	return end ? parse(text, end) : NULL;
}
