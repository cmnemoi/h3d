package h2d;

#if (js || interp)
// The JS build's version, drawn with PixiJS (h2d.pixi.PixiRenderer).
/** One tile to draw: its cut in the texture, and where (the 2D matrix of its top-left corner). */
typedef DrawCommand = {
	texture:h3d.mat.Texture,
	cutX:Int,
	cutY:Int,
	cutWidth:Int,
	cutHeight:Int,
	a:Float,
	b:Float,
	c:Float,
	d:Float,
	tx:Float,
	ty:Float,
	alpha:Float,
	?blendMode:BlendMode,
	/** A batch element's own color, multiplied with its picture (the fork's vertex color). */
	?vertexColor:h3d.Vector,
	/** PixiJS's 5 x 4 color matrix (straight colors, offsets in 0..1), or null when the picture is drawn as it is. */
	?colorMatrix:Array<Float>,
	/** The mask whose red multiplies the drawn alpha, cut and laid out like the drawn tile (the fork's alphaMap). */
	?alphaMap:{texture:h3d.mat.Texture, cutX:Int, cutY:Int, cutWidth:Int, cutHeight:Int},
	/** @spec html5.h2d::placement-follows-its-owner: where the same tile was drawn at the previous step. */
	?previous:Placement,
}

/** Where a tile is drawn: the 2D matrix of its top-left corner, and its alpha. */
typedef Placement = {
	a:Float,
	b:Float,
	c:Float,
	d:Float,
	tx:Float,
	ty:Float,
	alpha:Float,
}

/**
 * Where an owner's tiles were drawn at its last step, in drawing order: a drawable's, or a batch element's.
 * @spec html5.h2d::placement-follows-its-owner
 */
class PlacementHistory {
	static inline var VALUES_PER_PART = 7;

	var step = -1;
	var partsThisStep = 0;
	var partsLastStep = 0;
	var drawnLastStep = false;
	// Numbers only, so V8 keeps them unboxed: html5.h2d::commands-reused.
	var values:Array<Float> = [];

	public function new() {}

	/** The number of the owner's next tile in this step's drawing order. */
	public function nextPart(step:Int):Int {
		if (step != this.step) {
			drawnLastStep = this.step == step - 1;
			partsLastStep = partsThisStep;
			partsThisStep = 0;
			this.step = step;
		}
		return partsThisStep++;
	}

	/** Writes where this tile was drawn at the last step into `into`; false if it was not drawn then. */
	public function recall(part:Int, into:Placement):Bool {
		if (!drawnLastStep || part >= partsLastStep)
			return false;
		var start = part * VALUES_PER_PART;
		into.a = values[start];
		into.b = values[start + 1];
		into.c = values[start + 2];
		into.d = values[start + 3];
		into.tx = values[start + 4];
		into.ty = values[start + 5];
		into.alpha = values[start + 6];
		return true;
	}

	public function remember(part:Int, placement:Placement) {
		var start = part * VALUES_PER_PART;
		values[start] = placement.a;
		values[start + 1] = placement.b;
		values[start + 2] = placement.c;
		values[start + 3] = placement.d;
		values[start + 4] = placement.tx;
		values[start + 5] = placement.ty;
		values[start + 6] = placement.alpha;
	}
}

/**
 * Replaces the fork's GPU render context: drawing a tile records a command, in drawing order.
 * PixiRenderer shows the commands in the browser; the tests read them.
 * @spec html5.h2d::commands-reused: the commands, their color matrices and alpha maps are reused from frame to
 * frame, and callers give their quad in one scratch command: about 1 MB of garbage per frame came from new ones.
 */
class RenderContext {
	static inline var MATRIX_SIZE = 20;
	static inline var ROW_LENGTH = 5;
	static inline var OFFSET_COLUMN = 4;
	static inline var CHANNELS = 4;
	static inline var ALPHA = 3;

	public var frame:Int;
	public var drawn(default, null):Array<DrawCommand>;
	/** @spec html5.h2d::draw-between-steps: whether a tile moved at this step; if none did, the frames between steps would be the same. */
	public var moved(default, null):Bool;
	// What each command slot keeps from frame to frame.
	var commands:Array<DrawCommand> = [];
	var colorMatrices:Array<Array<Float>> = [];
	var alphaMaps:Array<{texture:h3d.mat.Texture, cutX:Int, cutY:Int, cutWidth:Int, cutHeight:Int}> = [];
	var scratch:DrawCommand = newCommand();

	public function new() {
		frame = 0;
		drawn = [];
	}

	public function startFrame() {
		frame++;
		drawn.resize(0);
		moved = false;
	}

	/** The scratch quad a drawable fills, then gives to drawQuad: valid until the next call. */
	public function scratchQuad():DrawCommand {
		return scratch;
	}

	/** The scratch quad, filled with these values. */
	public function quadFor(texture:h3d.mat.Texture, cutX:Int, cutY:Int, cutWidth:Int, cutHeight:Int, a:Float, b:Float, c:Float, d:Float,
			tx:Float, ty:Float, alpha:Float, ?vertexColor:h3d.Vector):DrawCommand {
		return fillQuad(scratch, texture, cutX, cutY, cutWidth, cutHeight, a, b, c, d, tx, ty, alpha, vertexColor);
	}

	public static function fillQuad(quad:DrawCommand, texture:h3d.mat.Texture, cutX:Int, cutY:Int, cutWidth:Int, cutHeight:Int, a:Float, b:Float,
			c:Float, d:Float, tx:Float, ty:Float, alpha:Float, vertexColor:h3d.Vector):DrawCommand {
		quad.texture = texture;
		quad.cutX = cutX;
		quad.cutY = cutY;
		quad.cutWidth = cutWidth;
		quad.cutHeight = cutHeight;
		quad.a = a;
		quad.b = b;
		quad.c = c;
		quad.d = d;
		quad.tx = tx;
		quad.ty = ty;
		quad.alpha = alpha;
		quad.vertexColor = vertexColor;
		return quad;
	}

	public static function newCommand():DrawCommand {
		return {texture: null, cutX: 0, cutY: 0, cutWidth: 0, cutHeight: 0, a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0, alpha: 1, blendMode: null,
			vertexColor: null, colorMatrix: null, alphaMap: null, previous: {a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0, alpha: 1}};
	}

	/** Same corner and axes as the fork's Drawable.emitTile: a tile is a quad with no transform of its own. */
	public function drawTile(drawable:Drawable, tile:Tile) {
		drawQuad(drawable, quadFor(tile.getTexture(), tile.x, tile.y, tile.cutWidth, tile.cutHeight, tile.stretchX(), 0, 0, tile.stretchY(),
			tile.dx, tile.dy, 1.0));
	}

	/**
	 * Draws a quad given in the drawable's space (like a batch element's), through the drawable's absolute matrix.
	 * Its owner is the batch element it shows, or the drawable itself.
	 */
	public function drawQuad(drawable:Drawable, quad:DrawCommand, ?owner:PlacementHistory) {
		var slot = drawn.length;
		if (slot == commands.length) {
			commands.push(newCommand());
			colorMatrices.push([for (_ in 0...MATRIX_SIZE) 0.0]);
			alphaMaps.push({texture: null, cutX: 0, cutY: 0, cutWidth: 0, cutHeight: 0});
		}
		var command = commands[slot];
		drawn.push(command);
		var alpha = quad.alpha * drawable.alpha;
		var colorMatrix = writeColorMatrix(colorMatrices[slot], quad.vertexColor, alpha, drawable.colorMatrix, drawable.color, drawable.colorAdd);
		command.texture = quad.texture;
		command.cutX = quad.cutX;
		command.cutY = quad.cutY;
		command.cutWidth = quad.cutWidth;
		command.cutHeight = quad.cutHeight;
		command.a = drawable.matA * quad.a + drawable.matC * quad.b;
		command.b = drawable.matB * quad.a + drawable.matD * quad.b;
		command.c = drawable.matA * quad.c + drawable.matC * quad.d;
		command.d = drawable.matB * quad.c + drawable.matD * quad.d;
		command.tx = drawable.absX + quad.tx * drawable.matA + quad.ty * drawable.matC;
		command.ty = drawable.absY + quad.tx * drawable.matB + quad.ty * drawable.matD;
		command.alpha = colorMatrix == null ? alpha : 1.0;
		command.blendMode = drawable.blendMode;
		command.colorMatrix = colorMatrix;
		command.alphaMap = drawable.alphaMap == null ? null : alphaMapOf(alphaMaps[slot], drawable.alphaMap);
		recallPreviousPlacement(command, owner == null ? drawable.placements : owner);
	}

	/** @spec html5.h2d::new-or-jumping-tile-snaps: a tile new to this step, or put back far away, starts where it is. */
	function recallPreviousPlacement(command:DrawCommand, history:PlacementHistory) {
		var part = history.nextPart(frame);
		var previous = command.previous;
		if (!history.recall(part, previous) || jumped(previous, command))
			copyPlacement(command, previous);
		else if (!samePlacement(previous, command))
			moved = true;
		history.remember(part, command);
	}

	/** Further than a quarter of the screen in one step: a tile put back elsewhere, not a move. To tune if a fast move snaps. */
	static function jumped(from:Placement, to:Placement):Bool {
		var maxStepDistance = hxd.System.width / 4;
		return Math.abs(to.tx - from.tx) > maxStepDistance || Math.abs(to.ty - from.ty) > maxStepDistance;
	}

	static function samePlacement(placement:Placement, other:Placement):Bool {
		return placement.a == other.a && placement.b == other.b && placement.c == other.c && placement.d == other.d && placement.tx == other.tx
			&& placement.ty == other.ty && placement.alpha == other.alpha;
	}

	static function copyPlacement(from:Placement, into:Placement) {
		into.a = from.a;
		into.b = from.b;
		into.c = from.c;
		into.d = from.d;
		into.tx = from.tx;
		into.ty = from.ty;
		into.alpha = from.alpha;
	}

	static function alphaMapOf(into:{texture:h3d.mat.Texture, cutX:Int, cutY:Int, cutWidth:Int, cutHeight:Int}, map:Tile) {
		into.texture = map.getTexture();
		into.cutX = map.x;
		into.cutY = map.y;
		into.cutWidth = map.width;
		into.cutHeight = map.height;
		return into;
	}

	/**
	 * @spec html5.h2d.color::color-like-fork-shader: the fork's fragment shader, as one matrix, written into `into`.
	 * The shader multiplies by the vertex color, then the alpha, then col *= colorMatrix (a row vector:
	 * out_j = sum of in_i * M_ij, like h3d.Vector.transform), then the color, then adds colorAdd.
	 */
	static function writeColorMatrix(into:Array<Float>, vertexColor:h3d.Vector, alpha:Float, matrix:h3d.Matrix, multiplied:h3d.Vector,
			added:h3d.Vector):Array<Float> {
		if (matrix == null && multiplied == null && added == null && isWhite(vertexColor))
			return null;
		for (output in 0...CHANNELS) {
			for (input in 0...CHANNELS)
				into[output * ROW_LENGTH + input] = before(vertexColor, alpha, input) * entryOf(matrix, input, output) * channelOf(multiplied, output, 1.0);
			into[output * ROW_LENGTH + OFFSET_COLUMN] = channelOf(added, output, 0.0);
		}
		return into;
	}

	/** What the shader multiplies the picture by before the matrix: the vertex color, its alpha times the drawable's. */
	static inline function before(vertexColor:h3d.Vector, alpha:Float, input:Int):Float {
		var vertexFactor = channelOf(vertexColor, input, 1.0);
		return input == ALPHA ? vertexFactor * alpha : vertexFactor;
	}

	static inline function channelOf(color:h3d.Vector, channel:Int, ifNone:Float):Float {
		return color == null ? ifNone : switch (channel) {
			case 0: color.x;
			case 1: color.y;
			case 2: color.z;
			default: color.w;
		}
	}

	/** The matrix's row `input`, column `output`; no matrix is the identity. */
	static function entryOf(matrix:h3d.Matrix, input:Int, output:Int):Float {
		if (matrix == null)
			return input == output ? 1.0 : 0.0;
		return switch (input * CHANNELS + output) {
			case 0: matrix._11; case 1: matrix._12; case 2: matrix._13; case 3: matrix._14;
			case 4: matrix._21; case 5: matrix._22; case 6: matrix._23; case 7: matrix._24;
			case 8: matrix._31; case 9: matrix._32; case 10: matrix._33; case 11: matrix._34;
			case 12: matrix._41; case 13: matrix._42; case 14: matrix._43; default: matrix._44;
		}
	}

	static function isWhite(color:h3d.Vector) {
		return color == null || (color.x == 1 && color.y == 1 && color.z == 1 && color.w == 1);
	}
}
#else
import h2d.Drawable.DrawableShader;
import h3d.mat.Texture;
import haxe.CallStack;
import haxe.ds.Vector;
import hxd.FloatBuffer;
import hxd.Stack;
import hxd.System;
import hxd.impl.ShaderLibrary;

class RenderContext {
	public var engine : h3d.Engine;
	public var time : Float;
	public var elapsedTime : Float;
	public var frame : Int;
	public var currentPass : Int = 0;
	public var buffer : hxd.FloatStack;
	public var scene:h2d.Scene;
	
	var currentObj : h2d.Drawable;
	var textures : Array<h3d.mat.Texture>;
	var streak:Int;
	
	public static inline var MAX_TEXTURES = #if sys 4 #else 1 #end;
	
	public function new(s:h2d.Scene) {
		frame = 0;
		time = 0.;
		elapsedTime = 1. / hxd.Stage.getInstance().getFrameRate();
		buffer = new hxd.FloatStack();
		textures = [];
		hxd.impl.ShaderLibrary.init();
		engine = h3d.Engine.getCurrent();
		scene = s;
	}
	
	public function reset() {
		flushTextures();
		currentObj = null;
		buffer.reset();
	}
	
	public function begin() {
		reset();
	}
	
	public function end() {
		flush();
	}
	
	function countTextures() {
		#if !flash
		var nb = 0;
		for ( t in textures) 
			if (t != null) 
				nb++;
		return nb==0?1:nb;
		#else
		return 1;
		#end
	}
	
	function beforeDraw(){
		var core = Tools.getCoreObjects();
		var mat = core.tmpMaterial;
		var tex = textures[0];
		var isTexPremul  = tex.flags.has(AlphaPremultiplied);
		var nbTex = countTextures();
		var shader = hxd.impl.ShaderLibrary.get(true,false,isTexPremul,currentObj.filter,nbTex);
		
		#if flash
			shader.tex = (tex=textures[0]);
		#else 
		if ( MAX_TEXTURES > 1 && nbTex > 1 ) {
			shader.tex = null;
			shader.setTextures( textures );
		}
		else {
			shader.tex = tex;
			shader.setTextures( null );
		}
		#end
		
		tex.filter = currentObj.filter ? Linear : Nearest;
		mat.depth( false, Always);
		
		if( shader.killAlpha != currentObj.killAlpha)
			shader.killAlpha = currentObj.killAlpha;
		
		#if sys
		shader.leavePremultipliedColors = false;
		#end 
		
		switch( currentObj.blendMode ) {
			
			case Normal:
				mat.blend(isTexPremul ? One : SrcAlpha, OneMinusSrcAlpha);
				
			case None:
				mat.blend(One, Zero);
				mat.sampleAlphaToCoverage = false;
				if( currentObj.killAlpha ){
					if ( engine.driver.hasFeature( SampleAlphaToCoverage )) {
						shader.killAlpha = false;
						mat.sampleAlphaToCoverage = true;
					}
				}
				
			case Add:
				mat.blend(isTexPremul ? One : SrcAlpha, One);
				
			case SoftAdd:
				mat.blend(OneMinusDstColor, One);
				
			case Multiply:
				mat.blend(DstColor, OneMinusSrcAlpha);
				
			case Erase:
				mat.blend(Zero, OneMinusSrcAlpha);
				
			case SoftOverlay:
				mat.blend(DstColor, One);
				
				#if sys
				shader.leavePremultipliedColors = true;
				#end
				
			case Screen:
				mat.blend(One, OneMinusSrcColor);
		}

		var core = Tools.getCoreObjects();
		shader.size = null;
		shader.uvPos = null;
		shader.uvScale = null;
		
		var tmp = core.tmpMatA;
		tmp.set(1, 0, 0, 1);
		shader.matA = tmp;
		
		var tmp = core.tmpMatB;
		tmp.set(0, 1, 0, 1);
		shader.matB = tmp;
		
		var cm = currentObj.writeAlpha ? 15 : 7;
		if( mat.colorMask != cm ) mat.colorMask = cm;
	
		mat.shader = shader;
		engine.selectMaterial(mat);
	}
	
	
	
	public function flush(force=false) {
		if ( buffer.length == 0 ) {
			reset();
			return;
		}
		
		beforeDraw();
		
		var tmp = engine.mem.allocStack( buffer, getStride(), 4, true);
		engine.renderQuadBuffer(tmp);
		tmp.dispose();
		
		reset();
		
		#if debug
		var fc = flushCause == null ? ("flushed by engine") : flushCause;
		hxd.System.trace4("emit current streak:" + (streak >> 2) + " flush cause:" + fc+ " nbTex:"+countTextures() );
		#end
		
		streak = 0;
	}
	
	/**
	 * @return true if draw was flushed
	 * @param	t
	 */
	public function addTexture(t:h3d.mat.Texture) : Int {
		for ( i in 0...MAX_TEXTURES ) 
			if ( t == textures[i] )
				return i;
			
		for ( i in 0...MAX_TEXTURES ) 
			if ( null == textures[i] ){
				textures[i] = t;
				return i;
			}
			
		return -1;
	}
	
	function flushTextures() {
		for ( i in 0...MAX_TEXTURES ) 
			textures[i] = null;
	}
	
	var flushCause = null;
	inline function setFlushCause(str:String) {
		#if debug
		flushCause = str;
		#end
	}
	
	public function beginDraw(	obj : h2d.Drawable, nTex:Texture ) : Int {
		var nTexture = nTex;
		var doFlush = false;
		
		var v = addTexture(nTex);
		if ( v == -1 ) {
			doFlush = true;
			setFlushCause("textures exhaustion");
		}
		
		//no need to flush for first object
		if( currentObj != null ){
		
			if ( obj.filter != currentObj.filter )	{
				doFlush = true;
				setFlushCause("filtering change");
			}
				
			if ( obj.blendMode != currentObj.blendMode ){	
				doFlush = true;
				setFlushCause("blendmode change");
			}
				
			if ( obj.killAlpha != currentObj.killAlpha ){
				doFlush = true;
				setFlushCause("kill alpha change");
			}
				
			if( textures[0]!=null)
				if ( nTexture.flags.has(AlphaPremultiplied) != textures[0].flags.has(AlphaPremultiplied) )	{
					doFlush = true;
					setFlushCause("premultiplication change");
				}
			
		}
		
		if ( doFlush ){
			flush();
			flushTextures();
			v = addTexture(nTexture);
			setFlushCause(null);
		}
		
		this.currentObj = obj;
		
		return v;
	}
	
	inline function getStride() {
		return #if sys 12 #else 8 #end;
	}
	
	public function emitVertex( x:Float, y:Float, u:Float, v:Float, color:h3d.Vector, slot : Int ) {
		buffer.push(x);
		buffer.push(y);
		buffer.push(u);
		buffer.push(v);
		
		buffer.push(color.r);
		buffer.push(color.g);
		buffer.push(color.b);
		buffer.push(color.a);
		
		#if sys
		buffer.push(slot==0?1.0:0.0);
		buffer.push(slot==1?1.0:0.0);
		buffer.push(slot==2?1.0:0.0);
		buffer.push(slot==3?1.0:0.0);
		#end
		
		streak++;
	}

}
#end
