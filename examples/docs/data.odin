package main

import "core:encoding/json"
import "core:fmt"
import "core:strings"

DOCS_JSON_BYTES :: #load("docs_data.json")

Inline_Span :: struct {
	start: int,
	end:   int,
	kind:  string, // "bold", "italic", "code"
}

Code_Case :: struct {
	label: string,
	note:  string,
	lang:  string,
	code:  string,
}

Doc_Block :: struct {
	kind:      string, // "h2", "h3", "p", "ul", "ol", "callout", "code", "case_tabs", "table", "widget"
	text:      string,
	title:     string,
	variant:   string,
	lang:      string,
	code:      string,
	widget_id: string,
	spans:     []Inline_Span,
	items:     []string,
	headers:   []string,
	rows:      [][]string,
	cases:     []Code_Case,
}

Guide_Page :: struct {
	id:       string,
	title:    string,
	summary:  string,
	keywords: string,
	blocks:   []Doc_Block,
}

Verbose_Chapter :: struct {
	num:         int,
	id:          string,
	group:       string,
	short_title: string,
	title:       string,
	files:       []string,
	summary:     string,
	keywords:    string,
	blocks:      []Doc_Block,
}

Api_Item :: struct {
	name:       string,
	kind:       string,
	file:       string,
	line:       int,
	platform:   string,
	is_private: bool,
	sig:        string,
	doc:        string,
	example:    string,
	cases:      []Code_Case,
}

Api_Category :: struct {
	id:         string,
	group:      string,
	title:      string,
	verbose_id: string,
	summary:    string,
	items:      []Api_Item,
}

Docs_Data :: struct {
	guide:          []Guide_Page,
	verbose:        []Verbose_Chapter,
	api_categories: []Api_Category,
}

load_docs_data :: proc(allocator := context.allocator) -> (data: Docs_Data, total_symbols: int, ok: bool) {
	err := json.unmarshal(DOCS_JSON_BYTES, &data, allocator = allocator)
	if err != nil {
		fmt.eprintln("Failed to parse embedded docs_data.json:", err)
		return {}, 0, false
	}
	for cat in data.api_categories {
		total_symbols += len(cat.items)
	}
	return data, total_symbols, true
}

contains_fold :: proc(haystack, needle: string) -> bool {
	if len(needle) == 0 do return true
	if len(haystack) < len(needle) do return false
	hl := strings.to_lower(haystack, context.temp_allocator)
	nl := strings.to_lower(needle, context.temp_allocator)
	return strings.contains(hl, nl)
}
