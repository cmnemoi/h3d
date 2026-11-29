package h2d.pixi;

import h2d.pixi.ColorMatrixBatch.ColorMatrixSprite;
import h2d.RenderContext.DrawCommand;
import js.html.webgl.RenderingContext;
import pixi.core.Pixi.BlendModes;
import pixi.core.display.Container;
import pixi.core.math.Matrix;
import pixi.core.renderers.webgl.Renderer;
import pixi.core.sprites.Sprite;
import pixi.core.textures.RenderTexture;
import pixi.core.textures.Texture;
import pixi.core.utils.Utils;

/**
 * Shows the h2d layer's draw commands with PixiJS: one PixiJS sprite per command, in drawing order.
 * @spec html5.h2d::tile-drawn-at-its-place
 */
class PixiRenderer {
	// PixiJS has no SoftAdd nor SoftOverlay: they get ids of their own, past PixiJS's.
	static inline var SOFT_ADD = 100;
	static inline var SOFT_OVERLAY = 101;
	static inline var WHITE = 0xFFFFFF;
	static inline var DEFAULT_BATCH = "batch";
	// Where PixiJS's 5 x 4 color matrix keeps each channel's own factor.
	static inline var RED_FACTOR = 0;
	static inline var GREEN_FACTOR = 6;
	static inline var BLUE_FACTOR = 12;
	static inline var ALPHA_FACTOR = 18;

	// Reused for every sprite, every frame: html5.h2d::commands-reused.
	static var placement = new Matrix();

	public var root(default, null):Container;
	var sprites:Array<ColorMatrixSprite>;
	// The alphaMap mask of each sprite, at the same index: made the first time a sprite needs one.
	var masks:Array<Sprite> = [];

	public function new(pixiRenderer:Renderer) {
		root = new Container();
		sprites = [];
		addBlendModesMissingFromPixi(pixiRenderer);
		prepareShaders(pixiRenderer);
	}

	/**
	 * @spec html5.h2d::shaders-ready-before-play: the first picture that uses a shader links it, up to 378 ms frozen.
	 * Each way this renderer draws is drawn once, off the page: the batch, the color plugin, a masked sprite.
	 */
	static function prepareShaders(pixiRenderer:Renderer) {
		var cases = new Container();
		var batched = new Sprite(Texture.WHITE);
		cases.addChild(batched);
		var colored = new ColorMatrixSprite(Texture.WHITE);
		colored.pluginName = ColorMatrixBatch.PLUGIN;
		colored.colorMatrix = [for (index in 0...20) index % 6 == 0 ? 1.0 : 0.0];
		cases.addChild(colored);
		var masked = new Sprite(Texture.WHITE);
		var mask = new Sprite(Texture.WHITE);
		masked.mask = mask;
		cases.addChild(mask);
		cases.addChild(masked);
		var target = RenderTexture.create(1, 1);
		pixiRenderer.render(cases, target);
		target.destroy(true);
		cases.destroy({children: true});
	}

	/**
	 * @spec html5.h2d.color::blend-mode-like-fork: the fork's SoftAdd and SoftOverlay are GPU factor pairs, which PixiJS can take as they are.
	 * PixiJS also looks every mode up in its premultiplied-alpha table, where a missing id would give no mode at all.
	 */
	static function addBlendModesMissingFromPixi(pixiRenderer:Renderer) {
		var factorsByMode = pixiRenderer.state.blendModes;
		factorsByMode[SOFT_ADD] = [RenderingContext.ONE_MINUS_DST_COLOR, RenderingContext.ONE];
		factorsByMode[SOFT_OVERLAY] = [RenderingContext.DST_COLOR, RenderingContext.ONE];
		for (modes in Utils.premultiplyBlendMode) {
			modes[SOFT_ADD] = SOFT_ADD;
			modes[SOFT_OVERLAY] = SOFT_OVERLAY;
		}
	}

	/**
	 * @spec html5.h2d.color::color-like-fork-shader: the fork's color, as one matrix on straight colors.
	 * @spec html5.h2d.color::multiplied-color-as-tint: a color that only multiplies is PixiJS's tint and alpha.
	 * @spec html5.h2d.color::color-matrix-in-batch: any other goes into the batch shader, not into a filter,
	 * which would cost two render target switches per sprite.
	 */
	static function showColor(sprite:ColorMatrixSprite, colorMatrix:Array<Float>) {
		sprite.tint = WHITE;
		sprite.pluginName = DEFAULT_BATCH;
		if (colorMatrix == null)
			return;
		if (onlyMultiplies(colorMatrix)) {
			sprite.tint = channelOf(colorMatrix[RED_FACTOR]) << 16 | channelOf(colorMatrix[GREEN_FACTOR]) << 8 | channelOf(colorMatrix[BLUE_FACTOR]);
			sprite.alpha = colorMatrix[ALPHA_FACTOR];
			return;
		}
		sprite.pluginName = ColorMatrixBatch.PLUGIN;
		sprite.colorMatrix = colorMatrix;
	}

	/** In PixiJS's 5 x 4 matrix, each output's factor of the same input is on the diagonal: every 6th number. */
	static function onlyMultiplies(colorMatrix:Array<Float>):Bool {
		for (index in 0...colorMatrix.length) {
			var factor = colorMatrix[index];
			var onDiagonal = index % 6 == 0;
			if (onDiagonal ? factor < 0 || factor > 1 : factor != 0)
				return false;
		}
		return true;
	}

	static function channelOf(factor:Float):Int {
		return Math.round(factor * 255);
	}

	/**
	 * @spec html5.h2d.color::alpha-map: a PixiJS sprite mask multiplies by its picture's red times its alpha,
	 * which is the fork's red for an opaque mask. The mask sprite lies exactly over the drawn sprite.
	 */
	function showAlphaMap(index:Int, sprite:Sprite, command:DrawCommand) {
		var mask = masks[index];
		if (command.alphaMap == null) {
			if (sprite.mask != null) sprite.mask = null;
			if (mask != null) mask.visible = false;
			return;
		}
		if (mask == null) {
			mask = new Sprite(Texture.EMPTY);
			masks[index] = mask;
			root.addChild(mask);
		}
		var map = command.alphaMap;
		if (mask.texture.baseTexture != map.texture.pixiTexture)
			mask.texture = new Texture(map.texture.pixiTexture);
		cutTo(mask.texture, map.cutX, map.cutY, map.cutWidth, map.cutHeight);
		// The mask's picture is stretched over the drawn cut, like the fork's alphaMap UVs; placement is where the sprite was just put.
		var widthRatio = command.cutWidth / map.cutWidth;
		var heightRatio = command.cutHeight / map.cutHeight;
		mask.transform.setFromMatrix(placement.set(placement.a * widthRatio, placement.b * widthRatio, placement.c * heightRatio,
			placement.d * heightRatio, placement.tx, placement.ty));

		mask.visible = true;
		sprite.mask = mask;
	}

	/** The PixiJS mode with the fork's factor pair (Drawable.setupShader), for premultiplied textures. */
	static function pixiBlendModeOf(mode:h2d.BlendMode):BlendModes {
		return switch (mode) {
			case null | Normal: BlendModes.NORMAL;
			case Add: BlendModes.ADD;
			case Multiply: BlendModes.MULTIPLY;
			case None: BlendModes.NONE;
			case Screen: BlendModes.SCREEN;
			case Erase: BlendModes.ERASE;
			case SoftAdd: cast SOFT_ADD;
			case SoftOverlay: cast SOFT_OVERLAY;
		}
	}

	/** A sprite's texture is its own (made when its base changed): its frame is moved in place, not replaced. */
	static function cutTo(texture:Texture, x:Int, y:Int, width:Int, height:Int) {
		var cut = texture.frame;
		if (cut.x == x && cut.y == y && cut.width == width && cut.height == height)
			return;
		cut.x = x;
		cut.y = y;
		cut.width = width;
		cut.height = height;
		texture.frame = cut;
	}

	/** @spec html5.h2d::draw-between-steps: each tile `fraction` of the way from its previous place to its own. */
	public function show(commands:Array<DrawCommand>, fraction:Float) {
		for (index in 0...commands.length)
			showCommand(index, spriteAt(index), commands[index], fraction);
		for (index in commands.length...sprites.length)
			sprites[index].visible = false;
	}

	function spriteAt(index:Int):ColorMatrixSprite {
		if (index == sprites.length) {
			var sprite = new ColorMatrixSprite(Texture.EMPTY);
			sprites.push(sprite);
			root.addChild(sprite);
		}
		return sprites[index];
	}

	function showCommand(index:Int, sprite:ColorMatrixSprite, command:DrawCommand, fraction:Float) {
		var pixiTexture = command.texture.pixiTexture;
		if (sprite.texture.baseTexture != pixiTexture)
			sprite.texture = new Texture(pixiTexture);
		cutTo(sprite.texture, command.cutX, command.cutY, command.cutWidth, command.cutHeight);
		var previous = command.previous;
		sprite.transform.setFromMatrix(placement.set(between(previous.a, command.a, fraction), between(previous.b, command.b, fraction),
			between(previous.c, command.c, fraction), between(previous.d, command.d, fraction), between(previous.tx, command.tx, fraction),
			between(previous.ty, command.ty, fraction)));

		sprite.alpha = between(previous.alpha, command.alpha, fraction);
		sprite.blendMode = pixiBlendModeOf(command.blendMode);
		showColor(sprite, command.colorMatrix);
		showAlphaMap(index, sprite, command);
		sprite.visible = true;
	}

	static inline function between(from:Float, to:Float, fraction:Float):Float {
		return from + (to - from) * fraction;
	}
}
