extends RefCounted

# Keep the authored landscape coordinates as the source for both layouts.
# Reflow existing controls so a window resize preserves focus and field contents.
const WIDE := Vector2(1440, 810)
const TALL := Vector2(800, 1120)


static func remember(item: CanvasItem) -> void:
    item.set_meta("wide_position", item.position)


static func place(item: CanvasItem, section: String, tall: bool) -> void:
    if not item.has_meta("wide_position"):
        return
    var origin: Vector2 = item.get_meta("wide_position")
    var position := origin
    var scale := 1.0
    if tall:
        if item.has_meta("tall_center"):
            scale = 0.72 if section == "home" else 0.43
            position = Vector2(400, 274) if section == "home" else Vector2(165, 190)
            position -= item.size * scale * 0.5
        elif section == "home" and origin.y < 600:
            scale = 0.90
            position = Vector2(62 if origin.x < 600 else 439, 544)
        elif origin.y >= 665:
            position.x = 64 if origin.x < 200 else (555 if origin.x > 900 else 263)
            position.y = 1007
        elif origin.x < 600 and origin.y > 550:
            position = Vector2(origin.x + 71, 251 + origin.y - 604)
        else:
            position = Vector2(74 + origin.x - 665, 365 + origin.y - (168 if section == "lobby" else 219))
    item.position = position
    item.scale = Vector2.ONE * scale
