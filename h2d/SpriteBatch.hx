package h2d;

#if (js || interp)
// The JS build's version, drawn with PixiJS (h2d.pixi.PixiRenderer).
// BatchElement and the element list are the fork's (delahee/h3d, BSD), unchanged.

private class ElementsIterator {
	var e : BatchElement;

	public inline function new(e) {
		this.e = e;
	}
	public inline function hasNext() {
		return e != null;
	}
	public inline function next() {
		var n = e;
		e = @:privateAccess e.next;
		return n;
	}
}

@:allow(h2d.SpriteBatch)
class BatchElement {

	/**
	 * call changePriority to update the priorty
	 */
	public var priority(default,null) : Int;

	public var x : hxd.Float32;
	public var y : hxd.Float32;

	public var scaleX : hxd.Float32;
	public var scaleY : hxd.Float32;

	public var skewX : hxd.Float32;
	public var skewY : hxd.Float32;

	//setting this will trigger parent property
	public var rotation : hxd.Float32;

	public var visible : Bool;
	public var alpha : Float;
	public var tile : Tile;
	public var color : h3d.Vector;
	public var batch(default, null) : SpriteBatch;

	var prev : BatchElement;
	var next : BatchElement;
	/** @spec html5.h2d::placement-follows-its-owner: a particle's own, so removing one does not slide the next ones */
	public var placements(default, null) : RenderContext.PlacementHistory;

	@:noDebug
	inline function new( t : h2d.Tile) {
		x = 0; y = 0; alpha = 1;
		placements = new RenderContext.PlacementHistory();
		rotation = 0; scaleX = scaleY = 1; skewX = 0; skewY = 0;
		priority = 0;
		color = new h3d.Vector(1, 1, 1, 1);
		tile = t;
		visible = true;
	}

	@:noDebug
	public function remove() {
		if(batch!=null)	batch.delete(this);
		tile = null;
		batch = null;
	}

	public var width(get, set):Float;
	public var height(get, set):Float;

	inline function get_width() return scaleX * tile.width;
	inline function get_height() return scaleY * tile.height;

	inline function set_width(w:Float) {
		scaleX = w / tile.width;
		return w;
	}

	inline function set_height(h:Float) {
		scaleY = h / tile.height;
		return h;
	}
	
	public function setSize(w:Float, h:Float) : Void {
		set_width(w);
		set_height(h);
	}

	public inline function setScale(v:hxd.Float32) {
		scaleX = v;
		scaleY = v;
	}

	public inline function scale(v:hxd.Float32) {
		scaleX *= v;
		scaleY *= v;
	}

	public inline function setPos(x:hxd.Float32, y:hxd.Float32) {
		this.x = x;
		this.y = y;
	}

	public inline function setColor(c:Int, ?a:Float = 1.0) {
		color.setColor((c & 0xffffff) | (0xff << 24) );
		color.a = a;
	}
	
	public inline function changePriority(v) {
		this.priority = v;
		if ( batch != null)
		{
			batch.delete(this);
			batch.add( this, v );
		}
		return v;
	}

}

/** The fork's SpriteBatch without its GPU buffers: its elements become quads in the RenderContext. */
class SpriteBatch extends Drawable {
	static inline var MAX_ELEMENTS = 4096;

	public var tile : Tile;
	public var length(default, null) : Int = 0;
	// The fork's vertex format switches: the layer always draws rotation, scale, color and alpha.
	public var hasRotationScale : Bool = true;
	public var hasVertexColor : Bool = true;
	public var hasVertexAlpha : Bool = true;

	var first : BatchElement;
	var last : BatchElement;
	var optimized = false;
	var computed = false;
	var quads : Array<RenderContext.DrawCommand> = [];
	var tmpMatrix = new Matrix();

	public function new(masterTile:h2d.Tile, ?parent : h2d.Sprite) {
		super(parent);

		if ( masterTile == null ) throw "masterTile is mandatory";

		var t = masterTile.clone();
		t.dx = 0;
		t.dy = 0;
		tile = t;
	}

	public inline function nbQuad() return length;

	public override function dispose() {
		super.dispose();
		removeAllElements();
		tile = null;
		first = null;
		last = null;
	}

	/** @spec html5.h2d.batch::static-until-invalidate: a static batch keeps its quads until invalidate(). */
	public function optimizeForStatic(onOff) {
		invalidate();
		optimized = onOff;
	}

	public function removeAllElements() {
		for( e in getElements() )
			e.remove();
	}

	public inline function invalidate() {
		computed = false;
	}

	public inline function getElements() {
		return new ElementsIterator(first);
	}

	/** @spec html5.h2d.batch::elements-in-list-order */
	override function draw( ctx : RenderContext ) {
		if ( first == null ) return;
		// @spec html5.h2d.batch::too-many-elements-draws-nothing
		if ( nbQuad() > MAX_ELEMENTS ) {
			#if debug
			throw "SpriteBatch asssertion : too many elements..." + nbQuad() + " is too much";
			#else
			return;
			#end
		}
		if ( !optimized ) {
			drawElements(ctx);
			return;
		}
		if ( !computed ) {
			quads = computeQuads();
			computed = true;
		}
		for ( quad in quads )
			ctx.drawQuad(this, quad);
	}

	/** A static batch keeps its quads until invalidated, like the fork's buffers; the others are drawn as they are. */
	function drawElements( ctx : RenderContext ) {
		var e = first;
		while ( e != null ) {
			if ( e.visible && e.tile != null )
				ctx.drawQuad(this, fillQuad(e, ctx.scratchQuad(), e.color), e.placements);
			e = e.next;
		}
	}

	function computeQuads() : Array<RenderContext.DrawCommand> {
		var computedQuads = [];
		var e = first;
		while ( e != null ) {
			if ( e.visible && e.tile != null )
				computedQuads.push(fillQuad(e, RenderContext.newCommand(), e.color == null ? null : e.color.clone()));
			e = e.next;
		}
		return computedQuads;
	}

	/** @spec html5.h2d.batch::element-drawn-through-batch: the fork's pushElemSRT, as a corner and two axes. */
	function fillQuad( e : BatchElement, quad : RenderContext.DrawCommand, color : h3d.Vector ) : RenderContext.DrawCommand {
		var t = e.tile;
		tmpMatrix.identity();
		tmpMatrix.skew(e.skewX, e.skewY);
		tmpMatrix.scale(e.scaleX, e.scaleY);
		tmpMatrix.rotate(e.rotation);
		tmpMatrix.translate(e.x, e.y);
		return RenderContext.fillQuad(quad, t.getTexture(), t.x, t.y, t.cutWidth, t.cutHeight, tmpMatrix.a * t.stretchX(), tmpMatrix.b * t.stretchX(),
			tmpMatrix.c * t.stretchY(), tmpMatrix.d * t.stretchY(), tmpMatrix.transformX(t.dx, t.dy), tmpMatrix.transformY(t.dx, t.dy), e.alpha, color);
	}

	@:noDebug
	public function add(e:BatchElement, ?prio=0) {
		invalidate();

		e.batch = this;
		e.priority = prio;

		//if ( prio == null )	{
			//if( first == null )
				//first = last = e;
			//else {
				//last.next = e;
				//e.prev = last;
				//last = e;
			//}
		//}
		//else {
			if( first == null ){
				first = last = e;
			}
			else {
				var cur = first;
				while ( e.priority <= cur.priority && cur.next != null) // Modified by Seb
					cur = cur.next;

				if ( cur.next == null ) {
					if ( cur.priority >= e.priority) {
						cur.next = e;
						e.prev = cur;

						if( last == cur)
							last = e;
						if ( first == cur )
							first = cur;
					}
					else {
						e.next = cur;
						e.prev = cur.prev;
						if( cur.prev!=null)
							cur.prev.next = e;
						cur.prev = e;
						if( first ==cur )
							first = e;
						if( last == cur )
							last = cur;
					}
				}
				else {
					var p = cur.prev;
					var n = cur;
					e.next = cur;
					cur.prev = e;
					e.prev = p;
					if ( p != null)
						p.next = e;

					if ( p == null )
						first = e;
				}
			}
		//}
		length++;
		return e;
	}

	/**
	 * no prio, means sprite will be pushed to back
	 * priority means higher is farther
	 */
	@:noDebug
	public inline function alloc(?t:h2d.Tile,?prio:Int) {
		return add(new BatchElement(t==null?tile:t), prio);
	}

	@:allow(h2d.BatchElement)
	@:noDebug
	function delete(e : BatchElement) {
		if( e.prev == null ) {
			if( first == e )
				first = e.next;
		} else
			e.prev.next = e.next;
		if( e.next == null ) {
			if( last == e )
				last = e.prev;
		} else
			e.next.prev = e.prev;

		e.prev = null;
		e.next = null;
		length--;
	}


}
#else

import h2d.SpriteBatch.BatchElement;
import h3d.impl.Buffer;
import haxe.Timer;
import hxd.Assert;
import hxd.FloatBuffer;
import hxd.System;

private class ElementsIterator {
	var e : BatchElement;

	public inline function new(e) {
		this.e = e;
	}
	public inline function hasNext() {
		return e != null;
	}
	public inline function next() {
		var n = e;
		e = @:privateAccess e.next;
		return n;
	}
}

@:allow(h2d.SpriteBatch)
class BatchElement {

	/**
	 * call changePriority to update the priorty
	 */
	public var priority(default,null) : Int;

	public var x : hxd.Float32;
	public var y : hxd.Float32;

	public var scaleX : hxd.Float32;
	public var scaleY : hxd.Float32;

	public var skewX : hxd.Float32;
	public var skewY : hxd.Float32;

	//setting this will trigger parent property
	public var rotation : hxd.Float32;

	public var visible : Bool;
	public var alpha : Float;
	public var tile : Tile;
	public var color : h3d.Vector;
	public var batch(default, null) : SpriteBatch;

	var prev : BatchElement;
	var next : BatchElement;

	@:noDebug
	inline function new( t : h2d.Tile) {
		x = 0; y = 0; alpha = 1;
		rotation = 0; scaleX = scaleY = 1; skewX = 0; skewY = 0;
		priority = 0;
		color = new h3d.Vector(1, 1, 1, 1);
		tile = t;
		visible = true;
	}

	@:noDebug
	public function remove() {
		if(batch!=null)	batch.delete(this);
		tile = null;
		batch = null;
	}

	public var width(get, set):Float;
	public var height(get, set):Float;

	inline function get_width() return scaleX * tile.width;
	inline function get_height() return scaleY * tile.height;

	inline function set_width(w:Float) {
		scaleX = w / tile.width;
		return w;
	}

	inline function set_height(h:Float) {
		scaleY = h / tile.height;
		return h;
	}
	
	public function setSize(w:Float, h:Float) : Void {
		set_width(w);
		set_height(h);
	}

	public inline function setScale(v:hxd.Float32) {
		scaleX = v;
		scaleY = v;
	}

	public inline function scale(v:hxd.Float32) {
		scaleX *= v;
		scaleY *= v;
	}

	public inline function setPos(x:hxd.Float32, y:hxd.Float32) {
		this.x = x;
		this.y = y;
	}

	public inline function setColor(c:Int, ?a:Float = 1.0) {
		color.setColor((c & 0xffffff) | (0xff << 24) );
		color.a = a;
	}
	
	public inline function changePriority(v) {
		this.priority = v;
		if ( batch != null)
		{
			batch.delete(this);
			batch.add( this, v );
		}
		return v;
	}

}

/**
	Allocates a new Spritebatch
	parameter `t` tile is the master tile of all the subsequent tiles will be a part of
	parameter `?parent` parent of the sbatch, the final sbatch will inherit transforms (cool ! )

	beware by default all transforms on subtiles ( batch elements ) are allowed but disabling them will enhance performances
	see `hasVertexColor`, `hasRotationScale`, `hasVertexAlpha`
 */
class SpriteBatch extends Drawable {

	public var tile : Tile;
	public var hasRotationScale : Bool; // costs is nearly 0
	public var hasVertexColor(default,set) : Bool; 
	public var hasVertexAlpha(default,set) : Bool; 

	var first : BatchElement;
	var last : BatchElement;
	var length : Int;

	var tmpBuf : hxd.FloatBuffer;

	var optimized : Bool;
	var computed : Bool;
	var optBuffer : Buffer;
	var optPos : Int;

	public function new(masterTile:h2d.Tile, ?parent : h2d.Sprite) {
		super(parent);

		if ( masterTile == null ) throw "masterTile is mandatory";

		var t = masterTile.clone();
		t.dx = 0;
		t.dy = 0;
		tile = t;

		hasVertexColor = true;
		hasRotationScale = true;
		hasVertexAlpha = true;

		tmpMatrix = new Matrix();
	}

	public inline function nbQuad() return length;

	public override function onDelete() {
		super.onDelete();
		if( optBuffer!=null){
			optBuffer.dispose();
			optBuffer = null;
		}
	}

	public override function dispose() {
		super.dispose();

		removeAllElements();
		tmpBuf = null;
		tile = null;
		first = null;
		last = null;
	}

	/**
	 * If your spritebatch often stays untouched
	 * hinting for staticness will help make a static buffer which will be many times faster than dynamic one
	 * this is best suited for backdrops and static tiling
	 *
	 * please call invalidate() in order to trigger TRS recomputation
	 */
	public function optimizeForStatic(onOff) {
		invalidate();
		optimized = onOff;
	}

	public function removeAllElements() {
		for( e in getElements() )
			e.remove();
	}

	inline function set_hasVertexColor(b) {
		hasVertexColor=shader.hasVertexColor = b;
		return b;
	}

	inline function set_hasVertexAlpha(b) {
		hasVertexAlpha=shader.hasVertexAlpha = b;
		return b;
	}

	public inline function invalidate() {
		computed = false;
		if ( optBuffer != null) optBuffer.dispose();
			optBuffer = null;
	}

	/**
	 */
	@:noDebug
	public function add(e:BatchElement, ?prio=0) {
		invalidate();

		e.batch = this;
		e.priority = prio;

		//if ( prio == null )	{
			//if( first == null )
				//first = last = e;
			//else {
				//last.next = e;
				//e.prev = last;
				//last = e;
			//}
		//}
		//else {
			if( first == null ){
				first = last = e;
			}
			else {
				var cur = first;
				while ( e.priority <= cur.priority && cur.next != null) // Modified by Seb
					cur = cur.next;

				if ( cur.next == null ) {
					if ( cur.priority >= e.priority) {
						cur.next = e;
						e.prev = cur;

						if( last == cur)
							last = e;
						if ( first == cur )
							first = cur;
					}
					else {
						e.next = cur;
						e.prev = cur.prev;
						if( cur.prev!=null)
							cur.prev.next = e;
						cur.prev = e;
						if( first ==cur )
							first = e;
						if( last == cur )
							last = cur;
					}
				}
				else {
					var p = cur.prev;
					var n = cur;
					e.next = cur;
					cur.prev = e;
					e.prev = p;
					if ( p != null)
						p.next = e;

					if ( p == null )
						first = e;
				}
			}
		//}
		length++;
		return e;
	}

	/**
	 * no prio, means sprite will be pushed to back
	 * priority means higher is farther
	 */
	@:noDebug
	public inline function alloc(?t:h2d.Tile,?prio:Int) {
		return add(new BatchElement(t==null?tile:t), prio);
	}

	@:allow(h2d.BatchElement)
	@:noDebug
	function delete(e : BatchElement) {
		if( e.prev == null ) {
			if( first == e )
				first = e.next;
		} else
			e.prev.next = e.next;
		if( e.next == null ) {
			if( last == e )
				last = e.prev;
		} else
			e.next.prev = e.prev;

		e.prev = null;
		e.next = null;
		length--;
	}


	@:noDebug
	public function pushElemSRT( tmp : FloatBuffer, e:BatchElement, pos :Int):Int {
		var t = e.tile;

		#if debug
		Assert.notNull( t , "all elem must have tiles");
		#end
		if ( t == null ) return 0;

		var px : hxd.Float32 = t.dx, py = t.dy;
		var hx : hxd.Float32 = t.width;
		var hy : hxd.Float32 = t.height;

		tmpMatrix.identity();
		tmpMatrix.skew(e.skewX,e.skewY);
		tmpMatrix.scale(e.scaleX, e.scaleY);
		tmpMatrix.rotate(e.rotation);
		tmpMatrix.translate(e.x, e.y);

		tmp[pos++] = tmpMatrix.transformX(px, py);// (px * ca + py * sa) * e.scale + e.x;
		tmp[pos++] = tmpMatrix.transformY(px, py);
		tmp[pos++] = t.u;
		tmp[pos++] = t.v;

		if( hasVertexAlpha)
			tmp[pos++] = e.alpha;
		if ( hasVertexColor ) {
			tmp[pos++] = e.color.x;
			tmp[pos++] = e.color.y;
			tmp[pos++] = e.color.z;
			tmp[pos++] = e.color.w;
		}
		var px = t.dx + hx, py = t.dy;
		tmp[pos++] = tmpMatrix.transformX(px, py);
		tmp[pos++] = tmpMatrix.transformY(px, py);
		tmp[pos++] = t.u2;
		tmp[pos++] = t.v;

		if( hasVertexAlpha)
			tmp[pos++] = e.alpha;
		if ( hasVertexColor ) {
			tmp[pos++] = e.color.x;
			tmp[pos++] = e.color.y;
			tmp[pos++] = e.color.z;
			tmp[pos++] = e.color.w;
		}
		var px : hxd.Float32 = t.dx, py = t.dy + hy;
		tmp[pos++] = tmpMatrix.transformX(px, py);
		tmp[pos++] = tmpMatrix.transformY(px, py);
		tmp[pos++] = t.u;
		tmp[pos++] = t.v2;
		if( hasVertexAlpha)
			tmp[pos++] = e.alpha;
		if ( hasVertexColor ) {
			tmp[pos++] = e.color.x;
			tmp[pos++] = e.color.y;
			tmp[pos++] = e.color.z;
			tmp[pos++] = e.color.w;
		}
		var px = t.dx + hx, py = t.dy + hy;
		tmp[pos++] = tmpMatrix.transformX(px, py);
		tmp[pos++] = tmpMatrix.transformY(px, py);
		tmp[pos++] = t.u2;
		tmp[pos++] = t.v2;
		if( hasVertexAlpha)
			tmp[pos++] = e.alpha;
		if ( hasVertexColor ) {
			tmp[pos++] = e.color.x;
			tmp[pos++] = e.color.y;
			tmp[pos++] = e.color.z;
			tmp[pos++] = e.color.w;
		}

		return pos;
	}

	@:noDebug
	public function pushElem( tmp : FloatBuffer, e:BatchElement, pos :Int):Int {
		var t = e.tile;

		#if debug
		Assert.notNull( t , "all elem must have tiles");
		#end
		if ( t == null ) return 0;

		var sx : hxd.Float32 = e.x + t.dx;
		var sy : hxd.Float32 = e.y + t.dy;

		tmp[pos++] = sx;
		tmp[pos++] = sy;
		tmp[pos++] = t.u;
		tmp[pos++] = t.v;
		if( hasVertexAlpha)
			tmp[pos++] = e.alpha;
		if ( hasVertexColor ) {
			tmp[pos++] = e.color.x;
			tmp[pos++] = e.color.y;
			tmp[pos++] = e.color.z;
			tmp[pos++] = e.color.w;
		}

		tmp[pos++] = sx + t.width;
		tmp[pos++] = sy;
		tmp[pos++] = t.u2;
		tmp[pos++] = t.v;
		if( hasVertexAlpha)
			tmp[pos++] = e.alpha;
		if ( hasVertexColor ) {
			tmp[pos++] = e.color.x;
			tmp[pos++] = e.color.y;
			tmp[pos++] = e.color.z;
			tmp[pos++] = e.color.w;
		}

		tmp[pos++] = sx;
		tmp[pos++] = sy + t.height;
		tmp[pos++] = t.u;
		tmp[pos++] = t.v2;
		if( hasVertexAlpha)
			tmp[pos++] = e.alpha;
		if ( hasVertexColor ) {
			tmp[pos++] = e.color.x;
			tmp[pos++] = e.color.y;
			tmp[pos++] = e.color.z;
			tmp[pos++] = e.color.w;
		}

		tmp[pos++] = sx + t.width;
		tmp[pos++] = sy + t.height;
		tmp[pos++] = t.u2;
		tmp[pos++] = t.v2;
		if( hasVertexAlpha)
			tmp[pos++] = e.alpha;
		if ( hasVertexColor ) {
			tmp[pos++] = e.color.x;
			tmp[pos++] = e.color.y;
			tmp[pos++] = e.color.z;
			tmp[pos++] = e.color.w;
		}

		return pos;
	}

	override function getBoundsRec( relativeTo, out ) {
		super.getBoundsRec(relativeTo, out);
		var e = first;
		while( e != null ) {
			var t = e.tile;
			if( hasRotationScale ) {
				var ca = Math.cos(e.rotation), sa = Math.sin(e.rotation);
				var hx = t.width, hy = t.height;
				var px = t.dx, py = t.dy;
				var x, y;

				tmpMatrix.identity();
				tmpMatrix.skew(e.skewX,e.skewY);
				tmpMatrix.scale(e.scaleX, e.scaleY);
				tmpMatrix.rotate(e.rotation);
				tmpMatrix.translate(e.x, e.y);

				x = tmpMatrix.transformX(px, py);
				y = tmpMatrix.transformY(px, py);
				addBounds(relativeTo, out, x, y,1e-10,1e-10);

				var px = t.dx + hx, py = t.dy;
				x = tmpMatrix.transformX(px, py);
				y = tmpMatrix.transformY(px, py);
				addBounds(relativeTo, out, x, y,1e-10,1e-10);

				var px = t.dx, py = t.dy + hy;
				x = tmpMatrix.transformX(px, py);
				y = tmpMatrix.transformY(px, py);
				addBounds(relativeTo, out, x, y,1e-10,1e-10);

				var px = t.dx + hx, py = t.dy + hy;
				x = tmpMatrix.transformX(px, py);
				y = tmpMatrix.transformY(px, py);
				addBounds(relativeTo, out, x, y,1e-10,1e-10);
			} else
				addBounds(relativeTo, out, e.x + tile.dx, e.y + tile.dy, tile.width, tile.height);
			e = e.next;
		}
	}

	var tmpMatrix:Matrix;

	inline function getStride() {
		var stride = 4;
		if ( hasVertexColor ) stride += 4;
		if ( hasVertexAlpha ) stride += 1;
		return stride;
	}

	function computeTRS()  	{
		if ( tmpBuf == null ) tmpBuf = new hxd.FloatBuffer();
		var stride = getStride();
		var len = (length + 1) * stride  * 4;
		if( tmpBuf.length < len)
			tmpBuf.grow( Math.ceil(len * 1.75) );

		var pos = 0;
		var e = first;
		var tmp = tmpBuf;

		if( hasRotationScale ){
			while ( e != null ) {
				if( e.visible )
					pos = pushElemSRT( tmp,e, pos);
				e = e.next;
			}
		}
		else {
			while ( e != null ) {
				if( e.visible )
					pos = pushElem( tmp,e, pos);
				e = e.next;
			}
		}
		computed = true;
		return pos;
	}

	@:noDebug
	override function draw( ctx : RenderContext ) {
		if ( first == null ) return;

		var stride = getStride();
		var pos = 0;
		if ( !computed || !optimized ) {
			optPos = pos = computeTRS();
		}
		else
			pos = optPos;

		var nverts = Std.int( pos / stride );

		if ( nbQuad() > 4096 ) {
			#if debug
			//are you really sure that is what you wanted to do...
			//smells like a leak...
			throw "SpriteBatch asssertion : too many elements..."+nbQuad()+" is too much";
			#else
			//prevent buffer fragmentations and crash
			return;
			#end
		}

		if( nbQuad() > 0 ){
			ctx.flush(true);

			var buffer = null;
			if( !optimized ){
				buffer = ctx.engine.mem.alloc(nverts, stride, 4,true);
				buffer.uploadVector(tmpBuf, 0, nverts);
			}else {
				if ( optBuffer == null || optBuffer.isDisposed() ) {
					optBuffer = ctx.engine.mem.alloc(nverts, stride, 4, false);
					optBuffer.uploadVector(tmpBuf, 0, nverts);
				}
				buffer = optBuffer;
			}
			setupShader(ctx.engine, tile, Drawable.BASE_TILE_DONT_CARE);
			ctx.engine.renderQuadBuffer(buffer);

			if( !optimized )
				buffer.dispose();
		}
	}

	@:noDebug
	public inline function getElements()  {
		return new ElementsIterator(first);
	}

	//public static var spin = 0;

	public inline function isEmpty() {
		return first == null;
	}

}
#end
