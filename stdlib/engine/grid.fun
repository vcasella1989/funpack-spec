@doc("Integer tile-grid helpers for grid games (Snake, roguelikes, board games). Cell is plain Eq/Hash data, so it works as a Map key and in a View join.")

import engine.prelude.{Int, Bool}

@doc("An integer grid cell.")
data Cell { x: Int, y: Int }

@doc("Every cell of a grid of the given size, in stable row-major order.")
extern fn grid_cells(size: Cell) -> [Cell]
@doc("The four orthogonally adjacent cells.")
extern fn neighbors(cell: Cell) -> [Cell]
@doc("Whether a cell lies within a grid of the given size.")
extern fn in_bounds(cell: Cell, size: Cell) -> Bool
