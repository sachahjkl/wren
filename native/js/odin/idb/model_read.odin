// One continuation per transaction. Keep a request pending across all of its reply chunks.
package idb

import "../wj"

Read_Kind :: enum { Get, List, Cursor, Index }
List_Mode :: enum u8 { Keys = 1, Values, Records }

// The resume flag adds the preceding chunk's last key and primary key to the frame.
LIST_RESUME :: 4

read_waiting :: proc "contextless" (ctx: ^wj.Context, T: wj.JSValue) -> bool {
	read := pget(ctx, T, "read")
	defer wj.JS_FreeValue(ctx, read)
	return wj.is_object(read)
}

@(private = "file")
new_read :: proc "contextless" (ctx: ^wj.Context, kind: Read_Kind) -> wj.JSValue {
	read := wj.JS_NewObjectProto(ctx, wj.NULL)
	if !wj.is_exception(read) { pset(ctx, read, "kind", wj.new_int32(i32(kind))) }
	return read
}

// The host only queues a result. It cannot deliver it on this call stack.
@(private = "file")
submit_read :: proc "contextless" (ctx: ^wj.Context, T, read: wj.JSValue, w: ^Wr) -> wj.JSValue {
	if pbool(ctx, T, "dead") { return wj.UNDEFINED }
	if wj.JS_HasException(ctx) { return wj.EXCEPTION }
	if w.oom { return wj.JS_ThrowOutOfMemory(ctx) }
	if read_waiting(ctx, T) { return wj.JS_ThrowInternalError(ctx, "IndexedDB: a read is already pending") }
	args := wr_u8array(ctx, w)
	if wj.is_exception(args) { return args }
	if wj.JS_SetPropertyStr(ctx, T, "read", wj.JS_DupValue(ctx, read)) < 0 {
		wj.JS_FreeValue(ctx, args)
		return wj.EXCEPTION
	}
	reply := host_call1(ctx, OP_READ, args)
	defer wj.JS_FreeValue(ctx, reply)
	status: i32
	if !wj.is_exception(reply) && wj.JS_ToInt32(ctx, &status, reply) == 0 && status == 0 { return wj.UNDEFINED }
	pset(ctx, T, "read", wj.UNDEFINED)
	return status == 0 ? wj.EXCEPTION : wj.JS_Throw(ctx, new_failure(ctx, status, nil))
}

read_result :: proc "contextless" (ctx: ^wj.Context, T: wj.JSValue, error: u8, data: []u8) {
	if pbool(ctx, T, "dead") { return }
	read := pget(ctx, T, "read")
	defer wj.JS_FreeValue(ctx, read)
	if !wj.is_object(read) { return }
	pset(ctx, T, "read", wj.UNDEFINED)
	value := wj.UNDEFINED
	if error == 0 {
		r := Rd{ p = data }
		switch Read_Kind(pint(ctx, read, "kind")) {
		case .Get: value = read_get_result(ctx, &r)
		case .List: value = read_list_result(ctx, T, read, &r)
		case .Cursor: value = read_cursor_result(ctx, read, &r)
		case .Index: value = read_index_result(ctx, T, read, &r)
		}
	}
	if pbool(ctx, T, "dead") || read_waiting(ctx, T) {
		if wj.is_exception(value) { wj.JS_FreeValue(ctx, wj.JS_GetException(ctx)) }
		wj.JS_FreeValue(ctx, value)
		return
	}
	R := pget(ctx, T, "currentRequest")
	pset(ctx, T, "currentRequest", wj.UNDEFINED)
	defer wj.JS_FreeValue(ctx, R)
	finish_entry(ctx, T, R, value, i32(error))
}

@(private = "file")
malformed_read :: proc "contextless" (ctx: ^wj.Context) -> wj.JSValue {
	return wj.JS_Throw(ctx, new_failure(ctx, E_UNKNOWN, "IndexedDB: a read reply is malformed"))
}

@(private = "file")
read_key_bytes :: proc "contextless" (ctx: ^wj.Context, r: ^Rd) -> wj.JSValue {
	bytes := rd_bytes(r)
	if r.bad { return malformed_read(ctx) }
	// The cursor keeps its encoded key between events, after the reply buffer is released.
	w := Wr{ ctx = ctx, p = raw_data(bytes), n = len(bytes) }
	return wr_u8array(ctx, &w)
}

@(private = "file")
read_key_value :: proc "contextless" (ctx: ^wj.Context, r: ^Rd) -> wj.JSValue {
	key := read_key_bytes(ctx, r)
	if wj.is_exception(key) { return key }
	defer wj.JS_FreeValue(ctx, key)
	return key_value(ctx, key)
}

@(private = "file")
read_value :: proc "contextless" (ctx: ^wj.Context, r: ^Rd) -> wj.JSValue {
	bytes := rd_bytes(r)
	if r.bad { return malformed_read(ctx) }
	return clone_deserialize(ctx, raw_data(bytes), uint(len(bytes)))
}

read_get :: proc "contextless" (ctx: ^wj.Context, T, store, index, range: wj.JSValue, key_only: bool) -> wj.JSValue {
	if key_only {
		args := [4]wj.JSValue{ num(ctx, u64(pint(ctx, T, "id"))), num(ctx, meta_id(ctx, store)), num(ctx, meta_id(ctx, index)), range }
		return h_exec(ctx, M.h_execGetKey, args[:])
	}
	bytes, ok := reply_bytes(ctx, range)
	if !ok { return wj.EXCEPTION }
	w := Wr{ ctx = ctx }
	defer wr_free(&w)
	req_writer(ctx, &w, T, REQ_GET, meta_id(ctx, store))
	wr_uv(&w, meta_id(ctx, index))
	wr_raw(&w, bytes)
	wr_u8(&w, 0) // Return a value, not just its key.
	read := new_read(ctx, .Get)
	if wj.is_exception(read) { return read }
	defer wj.JS_FreeValue(ctx, read)
	return submit_read(ctx, T, read, &w)
}

@(private = "file")
read_get_result :: proc "contextless" (ctx: ^wj.Context, r: ^Rd) -> wj.JSValue {
	found := rd_u8(r) != 0
	if r.bad { return malformed_read(ctx) }
	if !found { return wj.UNDEFINED }
	rd_bytes(r) // Skip the primary key.
	return read_value(ctx, r)
}

read_list :: proc "contextless" (ctx: ^wj.Context, T: wj.JSValue, data: [^]wj.JSValue) -> wj.JSValue {
	read := new_read(ctx, .List)
	if wj.is_exception(read) { return read }
	defer wj.JS_FreeValue(ctx, read)
	pset(ctx, read, "store", num(ctx, meta_id(ctx, data[1])))
	pset(ctx, read, "index", num(ctx, meta_id(ctx, data[2])))
	pset(ctx, read, "range", wj.JS_DupValue(ctx, data[3]))
	pset(ctx, read, "mode", wj.JS_DupValue(ctx, data[4]))
	pset(ctx, read, "flags", wj.JS_DupValue(ctx, data[5]))
	pset(ctx, read, "limit", wj.JS_DupValue(ctx, data[6]))
	pset(ctx, read, "result", wj.JS_NewArray(ctx))
	return read_list_chunk(ctx, T, read, nil)
}

@(private = "file")
read_list_chunk :: proc "contextless" (ctx: ^wj.Context, T, read: wj.JSValue, resume: []u8) -> wj.JSValue {
	range := pget(ctx, read, "range")
	defer wj.JS_FreeValue(ctx, range)
	bytes, ok := reply_bytes(ctx, range)
	if !ok { return wj.EXCEPTION }
	w := Wr{ ctx = ctx }
	defer wr_free(&w)
	req_writer(ctx, &w, T, REQ_GET_ALL, u64(pint(ctx, read, "store")))
	wr_uv(&w, u64(pint(ctx, read, "index")))
	wr_raw(&w, bytes)
	wr_u8(&w, u8(pint(ctx, read, "mode")))
	flags := u8(pint(ctx, read, "flags"))
	wr_u8(&w, flags | (len(resume) > 0 ? LIST_RESUME : 0))
	wr_uv(&w, u64(pint(ctx, read, "limit")))
	wr_raw(&w, resume)
	return submit_read(ctx, T, read, &w)
}

@(private = "file")
read_list_result :: proc "contextless" (ctx: ^wj.Context, T, read: wj.JSValue, r: ^Rd) -> wj.JSValue {
	out := pget(ctx, read, "result")
	defer wj.JS_FreeValue(ctx, out)
	length: i64
	if wj.JS_GetLength(ctx, out, &length) < 0 { return wj.EXCEPTION }
	mode := List_Mode(pint(ctx, read, "mode"))
	count := rd_uv(r)
	for i: u64 = 0; i < count && !r.bad; i += 1 {
		value: wj.JSValue
		switch mode {
		case .Keys: value = read_key_value(ctx, r)
		case .Values: value = read_value(ctx, r)
		case .Records:
			key := read_key_value(ctx, r)
			if wj.is_exception(key) { return key }
			defer wj.JS_FreeValue(ctx, key)
			primary := read_key_value(ctx, r)
			if wj.is_exception(primary) { return primary }
			defer wj.JS_FreeValue(ctx, primary)
			item := read_value(ctx, r)
			if wj.is_exception(item) { return item }
			defer wj.JS_FreeValue(ctx, item)
			value = make_record(ctx, key, primary, item)
		}
		if wj.is_exception(value) { return value }
		if wj.JS_SetPropertyInt64(ctx, out, length + i64(i), value) < 0 { return wj.EXCEPTION }
	}
	more := rd_u8(r) != 0
	if r.bad { return malformed_read(ctx) }
	if !more { return wj.JS_DupValue(ctx, out) }
	limit := u64(pint(ctx, read, "limit"))
	if count == 0 || (limit != 0 && count >= limit) { return malformed_read(ctx) }
	if limit != 0 { pset(ctx, read, "limit", num(ctx, limit - count)) }
	start := r.pos
	rd_bytes(r)
	rd_bytes(r)
	if r.bad { return malformed_read(ctx) }
	return read_list_chunk(ctx, T, read, r.p[start:r.pos])
}

read_cursor :: proc "contextless" (ctx: ^wj.Context, T, C: wj.JSValue, w: ^Wr) -> wj.JSValue {
	read := new_read(ctx, .Cursor)
	if wj.is_exception(read) { return read }
	defer wj.JS_FreeValue(ctx, read)
	pset(ctx, read, "cursor", wj.JS_DupValue(ctx, C))
	return submit_read(ctx, T, read, w)
}

@(private = "file")
read_cursor_result :: proc "contextless" (ctx: ^wj.Context, read: wj.JSValue, r: ^Rd) -> wj.JSValue {
	C := pget(ctx, read, "cursor")
	defer wj.JS_FreeValue(ctx, C)
	found := rd_u8(r) != 0
	if r.bad { return malformed_read(ctx) }
	key, primary, value := wj.NULL, wj.NULL, wj.UNDEFINED
	defer { wj.JS_FreeValue(ctx, key); wj.JS_FreeValue(ctx, primary); wj.JS_FreeValue(ctx, value) }
	if found {
		key = read_key_bytes(ctx, r)
		if wj.is_exception(key) { return key }
		primary = read_key_bytes(ctx, r)
		if wj.is_exception(primary) { return primary }
		if !pbool(ctx, C, "keyOnly") {
			value = read_value(ctx, r)
			if wj.is_exception(value) { return value }
		}
	}
	pset(ctx, C, "key", wj.JS_DupValue(ctx, key))
	pset(ctx, C, "pk", wj.JS_DupValue(ctx, primary))
	pset(ctx, C, "kv_cached", wj.FALSE)
	pset(ctx, C, "pv_cached", wj.FALSE)
	pset(ctx, C, "value", wj.JS_DupValue(ctx, value))
	pset(ctx, C, "gotValue", wj.new_bool(found))
	return found ? pget(ctx, C, "wrapper") : wj.NULL
}

read_index :: proc "contextless" (ctx: ^wj.Context, T, store, index: wj.JSValue) -> wj.JSValue {
	read := new_read(ctx, .Index)
	if wj.is_exception(read) { return read }
	defer wj.JS_FreeValue(ctx, read)
	pset(ctx, read, "store", wj.JS_DupValue(ctx, store))
	pset(ctx, read, "index", wj.JS_DupValue(ctx, index))
	return read_index_chunk(ctx, T, read, nil)
}

// Bound the number of index entries built in one event even for very small records.
@(private = "file")
INDEX_FILL_BATCH :: 256

@(private = "file")
read_index_chunk :: proc "contextless" (ctx: ^wj.Context, T, read: wj.JSValue, after: []u8) -> wj.JSValue {
	store := pget(ctx, read, "store")
	defer wj.JS_FreeValue(ctx, store)
	w := Wr{ ctx = ctx }
	defer wr_free(&w)
	req_writer(ctx, &w, T, REQ_GET_ALL, meta_id(ctx, store))
	wr_uv(&w, 0) // Read the object store.
	LOWER_OPEN :: 1 | 4 // A lower bound is present and excludes the preceding key.
	wr_u8(&w, len(after) > 0 ? LOWER_OPEN : 0)
	if len(after) > 0 { wr_bytes(&w, after) }
	wr_u8(&w, u8(List_Mode.Records))
	wr_u8(&w, 0) // Forward order.
	wr_uv(&w, INDEX_FILL_BATCH)
	return submit_read(ctx, T, read, &w)
}

@(private = "file")
read_index_result :: proc "contextless" (ctx: ^wj.Context, T, read: wj.JSValue, r: ^Rd) -> wj.JSValue {
	store := pget(ctx, read, "store")
	index := pget(ctx, read, "index")
	path := pget(ctx, index, "keyPath")
	defer { wj.JS_FreeValue(ctx, store); wj.JS_FreeValue(ctx, index); wj.JS_FreeValue(ctx, path) }
	multi := pbool(ctx, index, "multiEntry")
	count := rd_uv(r)
	after: []u8
	for i: u64 = 0; i < count && !r.bad; i += 1 {
		rd_bytes(r) // The index key for the store scan is unused.
		after = rd_bytes(r)
		value := read_value(ctx, r)
		if wj.is_exception(value) { return value }
		keys := index_keys(ctx, value, path, multi)
		wj.JS_FreeValue(ctx, value)
		if wj.is_exception(keys) { return keys }
		defer wj.JS_FreeValue(ctx, keys)
		length: i64
		if wj.JS_GetLength(ctx, keys, &length) < 0 { return wj.EXCEPTION }
		if length == 0 { continue }
		w := Wr{ ctx = ctx }
		req_writer(ctx, &w, T, REQ_INDEX_PUT, meta_id(ctx, store))
		wr_uv(&w, meta_id(ctx, index))
		wr_bytes(&w, after)
		wr_uv(&w, u64(length))
		for j in 0 ..< length {
			key := wj.JS_GetPropertyInt64(ctx, keys, j)
			bytes, ok := reply_bytes(ctx, key)
			if ok { wr_bytes(&w, bytes) }
			wj.JS_FreeValue(ctx, key)
			if !ok { wr_free(&w); return wj.EXCEPTION }
		}
		if wj.is_exception(exec_simple(ctx, &w)) { return wj.EXCEPTION }
	}
	more := rd_u8(r) != 0
	if r.bad { return malformed_read(ctx) }
	if more || count == INDEX_FILL_BATCH {
		if len(after) == 0 { return malformed_read(ctx) }
		return read_index_chunk(ctx, T, read, after)
	}
	pset(ctx, index, "ready", wj.TRUE)
	host_indexes := pget(ctx, store, "hostIndexes")
	defer wj.JS_FreeValue(ctx, host_indexes)
	length: i64
	if wj.JS_GetLength(ctx, host_indexes, &length) < 0 { return wj.EXCEPTION }
	if wj.JS_SetPropertyInt64(ctx, host_indexes, length, wj.JS_DupValue(ctx, index)) < 0 { return wj.EXCEPTION }
	return wj.UNDEFINED
}
