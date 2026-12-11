extends SceneTree

# Pixel checks require a real renderer (xvfb + Compatibility works in CI).
const Board = preload("res://scripts/board.gd")
const View = preload("res://scripts/board_view.gd")
const GRID_COLOR = Color("15202e")
var output = "res://build/grid-render"
var baseline_path = ""

func _initialize():
 for arg in OS.get_cmdline_user_args():
  if arg.begins_with("--output="): output = arg.trim_prefix("--output=")
  if arg.begins_with("--baseline="): baseline_path = arg.trim_prefix("--baseline=")
 run.call_deferred()

func matches(image: Image,point: Vector2i) -> bool:
 var color = image.get_pixelv(point)
 return absf(color.r-GRID_COLOR.r) < 0.01 and absf(color.g-GRID_COLOR.g) < 0.01 and absf(color.b-GRID_COLOR.b) < 0.01

func line_present(image: Image,point: Vector2i,horizontal: bool) -> bool:
 # The rasterizer can choose either pixel beside a fractional line position.
 # Search only across the line, at cell centers away from grid intersections.
 for offset in range(-1,2):
  var sample = point+Vector2i(0,offset) if horizontal else point+Vector2i(offset,0)
  if matches(image,sample): return true
 return false

func missing_samples(image: Image,view) -> int:
 var transform: Transform2D = view.get_global_transform_with_canvas()
 var missing = 0
 for row in range(1,20):
  for column in 10:
   var at = transform*(view._origin+Vector2(column+0.5,row)*view._cell)
   if not line_present(image,Vector2i(at.floor()),true): missing += 1
 for column in range(1,10):
  for row in 20:
   var at = transform*(view._origin+Vector2(column,row+0.5)*view._cell)
   if not line_present(image,Vector2i(at.floor()),false): missing += 1
 return missing

func inspect(script,label: String) -> int:
 var viewport = SubViewport.new()
 viewport.size = Vector2i(1100,1550)
 viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
 root.add_child(viewport)
 var view = script.new()
 view.player = {"name":"Grid rendering","das":167,"arr":33,"soft_drop":-1.0}
 view.own = true
 var state = Board.new(183,{},{"mode":"sprint"}).snapshot()
 state.piece = 0
 state.held = 0
 state.next = []
 view.data = state
 viewport.add_child(view)
 var cases = []
 var total_missing = 0
 var directory = output.path_join(label)
 DirAccess.make_dir_recursive_absolute(directory)
 for width in [320,410,490]:
  for height in [650,730]:
   for factor in [2.0/3.0,0.75,0.8,8.0/9.0,1.0,1.25,1.6,2.0]:
    for fraction in [0.0,0.37]:
     view.position = Vector2.ONE*(32.0+fraction)
     view.size = Vector2(width,height)
     view.scale = Vector2.ONE*factor
     view.queue_redraw()
     await process_frame
     await RenderingServer.frame_post_draw
     var image = viewport.get_texture().get_image()
     var missing = missing_samples(image,view)
     total_missing += missing
     cases.append({"width":width,"height":height,"scale":factor,"offset":fraction,"missing":missing})
     if width != 410 and height == 650 and is_equal_approx(factor,0.8) and fraction > 0:
      var bounds = Rect2i(Vector2i(30,30),Vector2i((view.size*factor).ceil())+Vector2i(6,6))
      var error = image.get_region(bounds).save_png(directory.path_join("grid-%d.png"%width))
      if error != OK:
       printerr("Could not save grid capture: "+error_string(error))
       total_missing += 1
 var report = FileAccess.open(directory.path_join("results.json"),FileAccess.WRITE)
 if report:
  report.store_string(JSON.stringify(cases," "))
 else:
  printerr("Could not save grid report")
  total_missing += 1
 print("GRID RENDER: %s, %d layouts, %d missing grid samples"%[label,cases.size(),total_missing])
 viewport.free()
 return total_missing

func run():
 if DisplayServer.get_name() == "headless":
  printerr("Grid pixel checks need a real rendering driver, not headless mode.")
  quit(1)
  return
 root.content_scale_size = Vector2i.ZERO
 root.size = Vector2i(64,64)
 if not baseline_path.is_empty():
  var baseline = load(baseline_path)
  if baseline == null:
   quit(1)
   return
  await inspect(baseline,"baseline")
 var missing = await inspect(View,"fixed")
 quit(1 if missing else 0)
