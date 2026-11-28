package h2d;

#if (js || interp)
/**
 * The fork's h2d.Interactive, with two changes for the PixiJS layer:
 * its background is a quad of the white texture tinted by the color, and eventToLocal
 * works in the fork's viewport space through the Scene, like the Scene's hit test.
 * @spec html5.h2d.interactive::events-like-fork
 */
@:access(h2d.Scene)
#end
class Interactive extends Drawable {

	/**
	Setting to null will disable cursor management
	*/
	public var cursor(default,set) : Null<hxd.System.Cursor>;
	public var isEllipse : Bool;
	public var blockEvents : Bool = true;
	public var propagateEvents : Bool = false;
	public var backgroundColor : Null<Int>;
	public var enableRightButton : Bool;
	var scene : Scene;
	var isMouseDown : Int;
#if !(js || interp)
	
#else

#end
	public function new(width, height, ?parent:h2d.Sprite) {
		super(parent);
		this.width = width;
		this.height = height;
		cursor = Button;
	}
#if !(js || interp)
	
#else

#end
	public override function set_width(w) 	return this.width=w;
	public override function set_height(h) 	return this.height=h;
	public override function get_width() 	return this.width;
	public override function get_height() 	return this.height;

	override function onAlloc() {
		this.scene = getScene();
		if( scene != null ) scene.addEventTarget(this);
		super.onAlloc();
	}

#if (js || interp)
	/** @spec html5.h2d.interactive::background-color: the fork draws a tile of that color, of the interactive's size. */
#end
	override function draw( ctx : RenderContext ) {
		if ( backgroundColor != null && (backgroundColor>>>24) > 0 ) {
#if !(js || interp)
			ctx.flush();
			drawTile(ctx,h2d.Tile.fromColor(backgroundColor,Std.int(width),Std.int(height)));
#else
			ctx.drawQuad(this, ctx.quadFor(h3d.mat.Texture.white(), 0, 0, 1, 1, Std.int(width), 0, 0, Std.int(height), 0, 0, 1.0,
				h3d.Vector.fromColor(backgroundColor)));
#end
		}
	}

	override function getBoundsRec( relativeTo, out ) {
		super.getBoundsRec(relativeTo, out);
		if( backgroundColor != null ) addBounds(relativeTo, out, 0, 0, Std.int(width), Std.int(height));
	}
#if !(js || interp)
	
#else

#end
	override function onParentChanged() {
		if( scene != null ) {
			scene.removeEventTarget(this);
			scene.addEventTarget(this);
		}
	}
#if !(js || interp)
	
#else

#end
	override function calcAbsPos() {
		super.calcAbsPos();
		// force a move event if we update the current over interactive
		if( scene != null && scene.currentOver == this ) {
			var stage = hxd.Stage.getInstance();
			var e = new hxd.Event(EMove, stage.mouseX, stage.mouseY);
			@:privateAccess scene.onEvent(e);
		}
	}
#if !(js || interp)
	
#else

#end
	override function onDelete() {
		if( scene != null ) {
			scene.removeEventTarget(this);
			if( scene.currentOver == this ) {
				scene.currentOver = null;
				if( cursor!=null)
					hxd.System.setCursor(Default);
			}
			if( scene.currentFocus == this )
				scene.currentFocus = null;
		}
		super.onDelete();
	}

	function checkBounds( e : hxd.Event ) {
		return switch( e.kind ) {
		case EOut, ERelease, EFocus, EFocusLost: false;
		default: true;
		}
	}
#if !(js || interp)
	
#else

#end
	@:allow(h2d.Scene)
	function handleEvent( e : hxd.Event ) {
		if ( width < 0 || height < 0 ){
			e.cancel = true;
			return;
		}
		if( isEllipse && checkBounds(e) ) {
			var cx = width * 0.5, cy = height * 0.5;
			var dx = (e.relX - cx) / cx;
			var dy = (e.relY - cy) / cy;
			if( dx * dx + dy * dy > 1 ) {
				e.cancel = true;
				return;
			}
		}
		if( propagateEvents ) e.propagate = true;
		if( !blockEvents ) e.cancel = true;
		switch( e.kind ) {
		case ESimulated://not this func concerns
		case EMove:
			onMove(e);
		case EPush:
			if( enableRightButton || e.button == 0 ) {
				isMouseDown = e.button;
				onPush(e);
			}
		case ERelease:
			if( enableRightButton || e.button == 0 ) {
				onRelease(e);
				if( !e.cancel && isMouseDown == e.button )
					onClick(e);
			}
			isMouseDown = -1;
		case EOver:
			if( cursor!=null)
				hxd.System.setCursor(cursor);
			onOver(e);
		case EOut:
			isMouseDown = -1;
			if( cursor!=null)
				hxd.System.setCursor(Default);
			onOut(e);
		case EWheel:
			onWheel(e);
		case EFocusLost:
			onFocusLost(e);
			if( !e.cancel && scene != null && scene.currentFocus == this ) scene.currentFocus = null;
		case EFocus:
			onFocus(e);
			if( !e.cancel && scene != null ) scene.currentFocus = this;
		case EKeyUp:
			onKeyUp(e);
		case EKeyDown:
			onKeyDown(e);
		}
	}
#if !(js || interp)
	
#else

#end
	function set_cursor(c) {
		this.cursor = c;
		if( scene != null && scene.currentOver == this )
			if( cursor!=null)
				hxd.System.setCursor(cursor);
		return c;
	}
#if !(js || interp)
	
#else

#end
	function eventToLocal( e : hxd.Event ) {
		// convert global event to our local space
		var x = e.relX, y = e.relY;
#if !(js || interp)
		var rx = x * scene.matA + y * scene.matB + scene.absX;
		var ry = x * scene.matC + y * scene.matD + scene.absY;
#else
		var rx = x * scene.viewportA(scene) + y * scene.viewportB(scene) + scene.viewportX(scene);
		var ry = x * scene.viewportC(scene) + y * scene.viewportD(scene) + scene.viewportY(scene);
#end
		var r = scene.height / scene.width;
#if !(js || interp)
		
#else

#end
		var i = this;
#if !(js || interp)
		
		var dx = rx - i.absX;
		var dy = ry - i.absY;
		
		var w1 = i.width * i.matA * r;
		var h1 = i.width * i.matC;
#else

		var dx = rx - scene.viewportX(i);
		var dy = ry - scene.viewportY(i);

		var w1 = i.width * scene.viewportA(i) * r;
		var h1 = i.width * scene.viewportC(i);
#end
		var ky = h1 * dx - w1 * dy;
#if !(js || interp)
		
		var w2 = i.height * i.matB * r;
		var h2 = i.height * i.matD;
#else

		var w2 = i.height * scene.viewportB(i) * r;
		var h2 = i.height * scene.viewportD(i);
#end
		var kx = w2 * dy - h2 * dx;
#if !(js || interp)
		
#else

#end
		var max = h1 * w2 - w1 * h2;
#if !(js || interp)
		
#else

#end
		e.relX = (kx * r / max) * i.width;
		e.relY = (ky / max) * i.height;
	}
#if !(js || interp)
	
#else

#end
	public function startDrag(callb,?onCancel) {
		scene.startDrag(function(event) {
			var x = event.relX, y = event.relY;
			eventToLocal(event);
			callb(event);
			event.relX = x;
			event.relY = y;
		},onCancel);
	}
#if !(js || interp)
	
#else

#end
	public function stopDrag() {
		scene.stopDrag();
	}
#if !(js || interp)
	
#else

#end
	public function focus() {
		if( scene == null )
			return;
		var ev = new hxd.Event(null);
		if( scene.currentFocus != null ) {
			if( scene.currentFocus == this )
				return;
			ev.kind = EFocusLost;
			scene.currentFocus.handleEvent(ev);
			if( ev.cancel ) return;
		}
		ev.kind = EFocus;
		handleEvent(ev);
	}
#if !(js || interp)
	
#else

#end
	public function blur() {
		if( scene == null )
			return;
		if( scene.currentFocus == this ) {
			var ev = new hxd.Event(null);
			ev.kind = EFocusLost;
			scene.currentFocus.handleEvent(ev);
		}
	}
#if !(js || interp)
	
#else

#end
	public override function sync(ctx) {
		super.sync(ctx);
		onSync();
	}
#if !(js || interp)
	
#else

#end
	public function hasFocus() {
		return scene != null && scene.currentFocus == this;
	}
#if !(js || interp)
	
#else

#end
	public dynamic function onOver( e : hxd.Event ) : Void {
	}

	public dynamic function onOut( e : hxd.Event ) : Void {
	}
#if !(js || interp)
	
#else

#end
	public dynamic function onPush( e : hxd.Event ) : Void {
	}

	public dynamic function onRelease( e : hxd.Event ) : Void {
	}

	public dynamic function onClick( e : hxd.Event ) : Void {
	}
#if !(js || interp)
	
#else

#end
	public dynamic function onMove( e : hxd.Event ) : Void {
	}

	public dynamic function onWheel( e : hxd.Event ) : Void {
	}

	public dynamic function onFocus( e : hxd.Event ) : Void {
	}
#if !(js || interp)
	
#else

#end
	public dynamic function onFocusLost( e : hxd.Event ) : Void {
	}

	public dynamic function onKeyUp( e : hxd.Event ) : Void {
	}

	public dynamic function onKeyDown( e : hxd.Event ) : Void {
	}
#if !(js || interp)
	
#else

#end
	public dynamic function onSync(  ) : Void {
	}
#if !(js || interp)
	
#else

#end
}