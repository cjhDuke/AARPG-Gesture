extends LevelTileMap

const EXTRA_DUNGEON_WALL := Rect2i( 19, 11, 4, 1 )
const FLOOR_ATLAS := preload( "res://tile_maps/dungeon.png" )
const PAVING := Vector2( 16, 16 )
const RUINS_LAYOUT := 1

@export_enum("Dungeon", "Ruins", "Wizard Hall") var layout: int
var _terrain: StoneWallLayout


func _ready() -> void:
	super._ready()
	if layout == 2:
		var paving := Node2D.new()
		paving.name = "HallPaving"
		paving.z_index = 1
		paving.draw.connect( _draw_hall_floor.bind( paving ) )
		add_child( paving )
		return
	_terrain = StoneWallLayout.new()
	_terrain.z_index = 1
	var is_ruins := layout == RUINS_LAYOUT
	var runs := StoneWallLayout.RUINS_WALL_RUNS.duplicate() if is_ruins else StoneWallLayout.DUNGEON_WALL_RUNS.duplicate()
	if layout == 0:
		runs.append( EXTRA_DUNGEON_WALL )
	_terrain.configure( runs, is_ruins, is_ruins )
	add_child( _terrain )


func get_ledge_rects() -> Array[Rect2]:
	return _terrain.get_ledge_rects() if is_instance_valid( _terrain ) else ( [] as Array[Rect2] )


func attach_wall_depth( arena: Node2D, actor_z: int ) -> bool:
	return is_instance_valid( _terrain ) and _terrain.attach_wall_depth( arena, actor_z )


func route_target( start: Vector2, target: Vector2 ) -> Vector2:
	return _terrain.route_target( start, target ) if is_instance_valid( _terrain ) else target


func _draw_hall_floor( canvas: Node2D ) -> void:
	# 中央铺成同一片冷灰石地。颜色层级和装饰集中在外圈，让战斗标记更易读。
	var floor_stone := Color(0.78, 0.84, 0.88)
	var border_stone := Color(0.57, 0.67, 0.76)
	for y in range(18):
		for x in range(1, 31):
			var is_border := x <= 4 or x >= 27 or y <= 2 or y >= 15
			var tone := border_stone if is_border else floor_stone
			var variation := posmod(x * 5 + y * 3 + x * y, 8)
			var tile := Vector2(float(variation) * PAVING.x, 0)
			var pos := Vector2(x, y) * PAVING
			canvas.draw_texture_rect_region(FLOOR_ATLAS, Rect2(pos, PAVING), Rect2(tile, PAVING), tone)

	var inset := Color("#394753")
	var trim := Color("#74828a")
	var accent := Color("#98846d")
	canvas.draw_rect(Rect2(78, 47, 356, 194), inset, false, 2.0)
	canvas.draw_rect(Rect2(80, 49, 352, 190), trim, false, 1.0)
	for x in [52, 460]:
		canvas.draw_line(Vector2(x, 49), Vector2(x, 239), inset, 3.0)
		canvas.draw_line(Vector2(x + 2, 49), Vector2(x + 2, 239), trim, 1.0)
		for y in [82, 144, 206]:
			var center := Vector2(x, y)
			canvas.draw_rect(Rect2(center - Vector2(8, 8), Vector2(16, 16)), inset)
			canvas.draw_rect(Rect2(center - Vector2(6, 6), Vector2(12, 12)), trim, false, 1.0)
			canvas.draw_colored_polygon(PackedVector2Array([
				center + Vector2(0, -4), center + Vector2(4, 0),
				center + Vector2(0, 4), center + Vector2(-4, 0),
			]), accent)
	# 入口门槛放在可走区下沿，保持正面进场的轴线。
	canvas.draw_rect(Rect2(206, 246, 100, 8), inset)
	canvas.draw_line(Vector2(208, 246), Vector2(304, 246), trim, 1.0)
	canvas.draw_line(Vector2(226, 250), Vector2(286, 250), accent, 1.0)
