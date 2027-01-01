class_name PixelOps
extends RefCounted
## Operations on small grids stored row by row. Id -1 means "outside the figure".

const CLEANUP_ROUNDS := 4


## Connected areas of equal ids. Returns { "labels": area index per cell (-1 outside),
## "sizes": cells per area, "cells": cell indices grouped by area, "starts": first position in
## "cells" of each area }. `diagonal` also joins cells that touch by a corner.
static func label(ids: PackedInt32Array, width: int, diagonal: bool) -> Dictionary:
	var count := ids.size()
	var labels := PackedInt32Array()
	labels.resize(count)
	labels.fill(-1)
	var cells := PackedInt32Array()
	var sizes := PackedInt32Array()
	var starts := PackedInt32Array()
	for seed_cell in count:
		var id := ids[seed_cell]
		if id < 0 or labels[seed_cell] >= 0: continue
		var area := starts.size()
		var head := cells.size()
		starts.append(head)
		cells.append(seed_cell)
		labels[seed_cell] = area
		while head < cells.size(): # `cells` doubles as the queue of the flood fill
			var cell := cells[head]
			head += 1
			for next in neighbours(cell, width, count, diagonal):
				if labels[next] >= 0 or ids[next] != id: continue
				labels[next] = area
				cells.append(next)
		sizes.append(cells.size() - starts[area])
	return { "labels": labels, "sizes": sizes, "cells": cells, "starts": starts }


## Cells touching `cell` inside the grid: 4, or 8 with `diagonal`.
static func neighbours(cell: int, width: int, count: int, diagonal: bool) -> PackedInt32Array:
	var out := PackedInt32Array()
	var x := cell % width
	var left := x > 0
	var right := x < width - 1
	var up := cell >= width
	var down := cell + width < count
	if up: out.append(cell - width)
	if left: out.append(cell - 1)
	if right: out.append(cell + 1)
	if down: out.append(cell + width)
	if not diagonal: return out
	if up and left: out.append(cell - width - 1)
	if up and right: out.append(cell - width + 1)
	if down and left: out.append(cell + width - 1)
	if down and right: out.append(cell + width + 1)
	return out


## Copy of `ids` where areas smaller than `min_area` took the id of the neighbour they touch
## most. `keep.call(id, neighbour_id, area) -> bool` can save an area. With `stride`, an area only
## joins neighbours whose id / stride equals its own (ids built as group * stride + value).
static func cleanup(ids: PackedInt32Array, width: int, min_area: int, keep: Callable, stride: int = 0) -> PackedInt32Array:
	var out := ids.duplicate()
	for i in CLEANUP_ROUNDS:
		var areas := label(out, width, false)
		var changed := false
		for area in areas.sizes.size():
			if areas.sizes[area] >= min_area: continue
			var cells: PackedInt32Array = areas.cells.slice(areas.starts[area], areas.starts[area] + areas.sizes[area])
			var id := out[cells[0]]
			var other := _most_touched(out, width, cells, id, stride)
			if other < 0 or keep.call(id, other, cells.size()): continue
			for cell in cells: out[cell] = other
			changed = true
		if not changed: break
	return out


## Id touched by the most border cells of an area, or -1 when it touches nothing.
## Equal counts are settled by the lower id, so the result never depends on order.
static func _most_touched(ids: PackedInt32Array, width: int, cells: PackedInt32Array, id: int, stride: int) -> int:
	var seen := {}
	var votes := {}
	for cell in cells:
		for next in neighbours(cell, width, ids.size(), false):
			if ids[next] < 0 or ids[next] == id or seen.has(next): continue
			if stride > 0 and ids[next] / stride != id / stride: continue
			seen[next] = true
			votes[ids[next]] = votes.get(ids[next], 0) + 1
	var best := -1
	for candidate in votes:
		if best < 0 or votes[candidate] > votes[best] or (votes[candidate] == votes[best] and candidate < best): best = candidate
	return best


## 1 where a value is above `low` and belongs to a stretch (8 neighbours) of at least
## `min_length` cells that also holds a value above `high`.
static func hysteresis(values: PackedFloat32Array, width: int, high: float, low: float, min_length: int) -> PackedByteArray:
	var ids := PackedInt32Array()
	ids.resize(values.size())
	for i in values.size(): ids[i] = 1 if values[i] > low else -1
	var out := PackedByteArray()
	out.resize(values.size())
	var areas := label(ids, width, true)
	for area in areas.sizes.size():
		if areas.sizes[area] < min_length: continue
		var cells: PackedInt32Array = areas.cells.slice(areas.starts[area], areas.starts[area] + areas.sizes[area])
		var strong := false
		for cell in cells: strong = strong or values[cell] > high
		if not strong: continue
		for cell in cells: out[cell] = 1
	return out
