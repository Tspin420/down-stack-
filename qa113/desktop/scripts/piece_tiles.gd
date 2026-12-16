extends RefCounted

const TILE_SIZE = 256
const TILE_GUTTER = 8
static var tiles: Array[AtlasTexture] = []


static func prepare():
    if not tiles.is_empty():
        return
    var image := Image.new()
    var error := image.load_png_from_buffer(FileAccess.get_file_as_bytes("res://neon/block-tiles.png"))
    if error != OK:
        push_error("Could not load the neon blocks")
        return
    image.generate_mipmaps()
    var texture := ImageTexture.create_from_image(image)
    var stride := TILE_SIZE + 2 * TILE_GUTTER
    for row in 3:
        for column in 8:
            var tile := AtlasTexture.new()
            tile.atlas = texture
            tile.region = Rect2(
                column * stride + TILE_GUTTER, row * stride + TILE_GUTTER, TILE_SIZE, TILE_SIZE
            )
            tile.filter_clip = true
            tiles.append(tile)


static func tile(kind: int, ghost: bool, lit: bool = false) -> Texture2D:
    return tiles[(2 if lit else (1 if ghost else 0)) * 8 + kind - 1]
