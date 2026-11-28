package hxd.res;

#if (js || interp)
// The JS build's version, drawn with PixiJS (h2d.pixi.PixiRenderer).
typedef FontBuildOptions = {
	?antiAliasing:Bool,
	?chars:String,
	?alphaPremultiplied:Bool,
	?noRetain:Bool,
	?to4444:Bool,
};

/**
 * The fork's FontBuilder draws each character of a vector font with a Flash TextField, packs the glyphs
 * into one texture and makes an h2d.Font of them. This one does the same with Canvas 2D.
 * The browser must have loaded the font first (FontBuilder.load): otherwise getFont fails and names it,
 * rather than drawing with a fallback font.
 * @spec html5.h2d.text::font-built-like-fork
 */
@:access(h2d.Font)
class FontBuilder {
	static var FONTS = new Map<String, h2d.Font>();
	static var FONT_ALIASES = new Map<String, String>();

	#if js
	public static function load(name:String, url:String):js.lib.Promise<Dynamic> {
		var face = new js.html.FontFace(name, 'url($url)');
		return face.load().then(function(loaded) {
			(cast js.Browser.document).fonts.add(loaded);
			return loaded;
		});
	}
	#end

	public static function getFont(name:String, size:Int, ?options:FontBuildOptions):h2d.Font {
		var name = FONT_ALIASES.exists(name) ? FONT_ALIASES.get(name) : name;
		var chars = options == null || options.chars == null ? hxd.Charset.DEFAULT_CHARS : options.chars;
		var key = name + "#" + size + "#" + chars;
		var font = FONTS.get(key);
		if (font == null) {
			font = build(name, size, chars);
			FONTS.set(key, font);
		}
		return font;
	}

	/** Registers a font made elsewhere (mt.heaps.TileFont), like the fork. */
	public static function addFont(name:String, font:h2d.Font) {
		FONTS.set(name, font);
	}

	public static function addFontAlias(name:String, realName:String) {
		FONT_ALIASES.set(name, realName);
	}

	public static function deleteFont(font:h2d.Font) {
		for (key in FONTS.keys())
			if (FONTS.get(key) == font)
				FONTS.remove(key);
	}

	public static function dispose() {
		FONTS = new Map();
	}

	#if js
	static function build(name:String, size:Int, chars:String):h2d.Font {
		var cssFont = size + 'px "' + name + '"';
		var document:Dynamic = js.Browser.document;
		// document.fonts.check() answers true for a family it does not know: it would draw with a fallback font.
		if (!isLoaded(name))
			throw 'Font "$name" is not loaded: call FontBuilder.load before FontBuilder.getFont';

		var canvas = js.Browser.document.createCanvasElement();
		var context = canvas.getContext2d();
		context.font = cssFont;
		var font = new h2d.Font(name, size);
		font.lineHeight = 0;

		// Same sizes as the fork: the advance rounded up, plus one pixel; a character 1 px wide has no glyph.
		var codes = [for (index in 0...chars.length) chars.charCodeAt(index)];
		var sizes:Array<{w:Int, h:Int}> = [];
		var surface = 0;
		for (index in 0...codes.length) {
			var metrics:Dynamic = context.measureText(String.fromCharCode(codes[index]));
			var w = Math.ceil(metrics.width) + 1;
			if (w == 1) continue;
			var h = Math.ceil(metrics.fontBoundingBoxAscent + metrics.fontBoundingBoxDescent) + 1;
			surface += (w + 4) * (h + 4);
			if (h > font.lineHeight) font.lineHeight = h;
			sizes[index] = {w: w, h: h};
		}

		// Same packing as the fork: a power-of-two square, then halved while it holds, doubled when full.
		var side = Math.ceil(Math.sqrt(surface));
		var width = 1;
		while (side > width) width <<= 1;
		var height = width;
		while (width * height >> 1 > surface) height >>= 1;
		var placed:Array<{code:Int, x:Int, y:Int, w:Int, h:Int}> = null;
		while (placed == null) {
			placed = [];
			var x = 0, y = 0, lineH = 0;
			for (index in 0...codes.length) {
				var size = sizes[index];
				if (size == null) continue;
				x += 4;
				if (x + size.w > width) {
					x = 0;
					y += lineH + 1;
				}
				if (y + size.h > height) {
					height <<= 1;
					placed = null;
					break;
				}
				placed.push({code: codes[index], x: x, y: y, w: size.w, h: size.h});
				if (size.h + 4 > lineH) lineH = size.h + 4;
				x += size.w + 4;
			}
		}

		canvas.width = width;
		canvas.height = height;
		context.font = cssFont;
		// Chrome thickens light text on a transparent canvas: the glyphs are drawn black, then painted white
		// with their alpha kept, which gives Flash's weight.
		context.fillStyle = "#000000";
		// Like a Flash TextField, the line's top is the font's ascent above the baseline (Canvas's "top" is the em box's).
		context.textBaseline = "alphabetic";
		var ascent:Float = (context.measureText("H") : Dynamic).fontBoundingBoxAscent;
		for (glyph in placed)
			context.fillText(String.fromCharCode(glyph.code), glyph.x, glyph.y + ascent);
		context.globalCompositeOperation = "source-in";
		context.fillStyle = "#FFFFFF";
		context.fillRect(0, 0, width, height);
		// The texture is made once the glyphs are drawn, so PixiJS never uploads an empty canvas.
		var texture = h3d.mat.Texture.fromPixi(atlasTexture(canvas));
		for (glyph in placed) {
			var tile = new h2d.Tile(texture, glyph.x, glyph.y, glyph.w - 1, glyph.h - 1);
			font.glyphs.set(glyph.code, new h2d.Font.FontChar(tile, glyph.w - 1));
		}
		font.tile = h2d.Tile.fromTexture(texture);
		return font;
	}

	static function isLoaded(name:String):Bool {
		var faces:Dynamic = (cast js.Browser.document).fonts;
		var loaded = false;
		faces.forEach(function(face:Dynamic) {
			if (face.family == name || face.family == '"$name"')
				loaded = loaded || face.status == "loaded";
		});
		return loaded;
	}

	static function atlasTexture(canvas:js.html.CanvasElement):pixi.core.textures.BaseTexture {
		var texture = pixi.core.textures.BaseTexture.from(canvas);
		texture.mipmap = pixi.core.Pixi.MipmapModes.OFF;
		return texture;
	}
	#else
	static function build(name:String, size:Int, chars:String):h2d.Font {
		throw "Font building needs a browser (Canvas 2D)";
	}
	#end
}
#else
import haxe.Utf8;

typedef FontBuildOptions = {
	?antiAliasing : Bool,
	?chars : String,
	?alphaPremultiplied:Bool,
	?noRetain:Bool,
	
	?to4444:Bool,
	?filters:Array<flash.filters.BitmapFilter>,
};

/**
	FontBuilder allows to dynamicaly create a Bitmap font from a vector font.
	Depending on the platform this might require the font to be available as part of the resources,
	or it can be embedded manually with hxd.res.Embed.embedFont
**/
@:access(h2d.Font)
@:access(h2d.Tile)
class FontBuilder {

	var font : h2d.Font;
	var options : FontBuildOptions;
	var innerTex : h3d.mat.Texture;
	var tiles : Array<h2d.Tile>;
	
	static var FONTS = new Map<String,h2d.Font>();
	static var FONT_ALIASES = new Map<String,String>();

	function new(name, size, opt) {
		var name = FONT_ALIASES.exists( name ) ? FONT_ALIASES.get(name) : name;
		this.font = new h2d.Font(name, size);
		this.options = opt == null ? { } : opt;
		if( options.antiAliasing == null ) options.antiAliasing = true;
		if ( options.chars == null ) options.chars = hxd.Charset.DEFAULT_CHARS;
		if ( options.alphaPremultiplied == null ) options.alphaPremultiplied = #if flash true #else false #end;
		
		if ( options.to4444 == null ) options.to4444 = #if cpp true #else false #end;
		
		#if flash
		options.to4444 = false;
		#end
		
		#if cpp
		var drv = h3d.Engine.getCurrent().getNativeDriver();
		if ( !drv.supports4444)
			options.to4444 = false;
		#end
	}
	
	public static function dispose() {
		for( f in FONTS )
			f.dispose();
		FONTS = new Map();
	}
	
	#if (flash||openfl)
	function buildPixels( firstBuild : Bool ) : hxd.Pixels {
		if( firstBuild )
			font.lineHeight = 0;
		var tf = new flash.text.TextField();
		
		var fmt = tf.defaultTextFormat;
		fmt.font = font.name;
		fmt.size = font.size;
		fmt.color = 0xFFFFFF;
		tf.defaultTextFormat = fmt;
		
		var fs = flash.text.Font.enumerateFonts();
		for( f in fs )
			if( f.fontName == font.name ) {
				tf.embedFonts = true;
				break;
			}
	#if false
		#if(!flash&&openfl)
			if ( ! tf.embedFonts ) 
				throw "Impossible to interpret not embedded fonts, use one among " +
				Lambda.map(flash.text.Font.enumerateFonts(),function(fnt)return fnt.fontName);
		#end
	#end	
		if ( options.antiAliasing ) {
			tf.gridFitType = flash.text.GridFitType.SUBPIXEL;
			tf.antiAliasType = flash.text.AntiAliasType.ADVANCED;
		}
		
		var fpx = 0;
		var fpy = 0;
			
		if (options.filters != null) {
			tf.filters = options.filters;
			for ( f in options.filters) {
				var g = Std.instance( f , flash.filters.GlowFilter);
				if ( g != null) {
					fpx = hxd.Math.imax( fpx, Math.ceil(g.blurX));
					fpy = hxd.Math.imax( fpy, Math.ceil(g.blurY));
				}
			}
		}
		
		var surf = 0;
		var sizes = [];
		var allChars = options.chars;
		var allCC = getUtf8StringAsArray(options.chars);
		#if sys
		var allCCBytes = isolateUtf8Blocs(allCC);
		#end
		
		for ( i in 0...allCC.length ) {
			#if flash
			tf.text = options.chars.charAt(i);
			#elseif sys
			tf.text = options.chars.substr(allCCBytes[i].pos, allCCBytes[i].len);
			#end
			
			var w = (Math.ceil(tf.textWidth)+1);
			if( w == 1 ) continue;
			var h = (Math.ceil(tf.textHeight)+1);//incorrect on font with big descent ( Arial maj 64px on windows... )
			
			surf += (w+4) * (h+4);
			if( firstBuild && h > font.lineHeight )
				font.lineHeight = h;
			sizes[i] = { w:w + fpx , h:h + fpy };
		}
		var side = Math.ceil( Math.sqrt(surf) );
		var width = 1;
		while( side > width )
			width <<= 1;
		
		var height = width;
		while( width * height >> 1 > surf )
			height >>= 1;
		var bmp;
		
		do {
			bmp = new flash.display.BitmapData(width, height, true, 0);
			bmp.lock();
			bmp.fillRect(bmp.rect, 0);
			if( firstBuild )
				font.glyphs = new Map();
			tiles = [];
			var m = new flash.geom.Matrix();
			var x = 0, y = 0, lineH = 0;
			
			for ( i in 0...allCC.length ) {
				var size = sizes[i];
				if( size == null ) continue;
				var w = size.w;
				var h = size.h;
				
				//add padding
				x += 4;
				
				if( x + w > width ) {
					x = 0;
					y += lineH + 1;
				}
				// no space, resize
				if( y + h > height ) {
					bmp.dispose();
					bmp = null;
					height <<= 1;
					break;
				}
				m.tx = x - 2 + fpx;
				m.ty = y - 2 + fpy;
				
				#if flash
				tf.text = options.chars.charAt(i);
				#elseif sys
				tf.text = options.chars.substr(allCCBytes[i].pos, allCCBytes[i].len);
				#end
				
				bmp.draw(tf, m,true);
				if( firstBuild ){
					var t = new h2d.Tile(null, x, y, w - 1, h - 1);
					tiles.push(t);
					font.glyphs.set(allCC[i], new h2d.Font.FontChar(t,w-1));
				}
				// next element
				if( h+4 > lineH ) lineH = h+4;//add some vpad
				x += w + 4;//add some xpad
			}
		} while( bmp == null );
		
		var pixels = hxd.BitmapData.fromNative(bmp).getPixels();
		bmp.dispose();
		
		if( !options.to4444){
			pixels.convert(BGRA);
			if( options.alphaPremultiplied ){
				pixels.flags.set( AlphaPremultiplied );
				inline function premul(v,a){
					return hxd.Math.f2b( hxd.Math.b2f(v)*hxd.Math.b2f(a) );
				}

				var mem = hxd.impl.Memory.select(pixels.bytes.bytes);
				for( i in 0...pixels.width*pixels.height ) {
					var p = (i << 2);

					var b = mem.b(p);
					var g = mem.b(p+1);
					var r = mem.b(p+2);
					var a = mem.b(p+3);
					
					mem.wb(p,   premul(b,a));
					mem.wb(p+1, premul(g,a));
					mem.wb(p+2, premul(r,a));
					mem.wb(p+3, a);
				}

				mem.end();
			}
		}
		else {	
			pixels = pixels.transcode(Mixed(4, 4, 4, 4));
		}

		return pixels;
	}

	function build() : h2d.Font {
		var pixels = buildPixels( true );

		if ( innerTex != null) {
			innerTex.destroy();
			innerTex = null;
		}
		innerTex = h3d.mat.Texture.fromPixels(pixels, !options.noRetain);
		if( options.noRetain ){
			innerTex.realloc = function(){
				if( innerTex.pixels!=null && innerTex.pixels.bytes!=null )
					innerTex.uploadPixels(innerTex.pixels);
				else
					innerTex.uploadPixels(buildPixels(false));
			}
		}
		innerTex.name = "tex font-name:" + font.name+" size:"+font.size;
		font.tile = h2d.Tile.fromTexture(innerTex);
		for( t in tiles )
			t.setTexture( innerTex );
		return font;
	}
	
	#else
	
	function build() {
		throw "Font building not supported on this platform";
		return null;
	}
	
	#end
	
	public static function addFontAlias(name:String, realName:String) {
		FONT_ALIASES.set( name, realName);
	}
	
	public static function addFont( name:String, fnt:h2d.Font ) {
		FONTS.set( name, fnt );
	}
	
	public static function hasFont( name : String, size : Int, ?options : FontBuildOptions) {
		return FONTS.exists( getFontKey(name, size, options ) );
	}
	
	static function getFontKey( name : String, size : Int, ?options : FontBuildOptions ) {
		var key = name + "#" + size;
		if ( options != null){
			key += "opt-aa:" + options.antiAliasing;
			if( options.chars != null )
				key += ";opt-chars:" + haxe.crypto.Crc32.make(haxe.io.Bytes.ofString(options.chars));
			key += ";opt-premul:" + options.alphaPremultiplied;
			
			if (options.filters != null && options.filters.length > 0) {
				var buf = new haxe.io.BytesBuffer();
				for (filter in options.filters) {
					var cls = Type.getClass(filter);
					buf.addString(Type.getClassName(cls));
					for (field in Type.getInstanceFields(cls)) {
						if (Reflect.hasField(filter, field)) {
							var s = Reflect.field(filter, field);
							if (s != null) buf.addString(s);
						}
					}
				}
				key += ";opt-filters:" + haxe.crypto.Crc32.make(buf.getBytes());
			}
		}
		return key;
	}
	
	public static function getFont( name : String, size : Int, ?options : FontBuildOptions ) : h2d.Font {
		var key = getFontKey( name, size, options );
		var f = FONTS.get(key);
		if ( f != null ) {
			var tex = f.tile.innerTex;
			if ( !tex.isDisposed() ) return f;
			if ( tex.isDisposed() && !f.isBuildable ){
				tex.realloc();			
				return f;
			}
			//let it pass to inner builder;
		}
		f = new FontBuilder(name, size, options).build();
		FONTS.set(key, f);
		return f;
	}
	
	public static function computeFontTextureSize( name : String, size : Int, ?options : FontBuildOptions ) : { width : Int, height : Int } {
		var builder = new FontBuilder(name, size, options);
		
		var font    = builder.font;
		var options = builder.options;
		var tf      = new flash.text.TextField();
		
		var fmt = tf.defaultTextFormat;
		fmt.font = font.name;
		fmt.size = font.size;
		fmt.color = 0xFFFFFF;
		tf.defaultTextFormat = fmt;
		
		var fs = flash.text.Font.enumerateFonts();
		for( f in fs )
			if( f.fontName == font.name ) {
				tf.embedFonts = true;
				break;
			}
		if ( options.antiAliasing ) {
			tf.gridFitType = flash.text.GridFitType.SUBPIXEL;
			tf.antiAliasType = flash.text.AntiAliasType.ADVANCED;
		}
		
		if (options.filters != null) {
			tf.filters = options.filters;
		}
		
		var surf = 0;
		var sizes = [];
		var allChars = options.chars;
		var allCC = getUtf8StringAsArray(options.chars);
		#if sys
		var allCCBytes = isolateUtf8Blocs(allCC);
		#end
		
		for ( i in 0...allCC.length ) {
			#if flash
			tf.text = options.chars.charAt(i);
			#elseif sys
			tf.text = options.chars.substr(allCCBytes[i].pos, allCCBytes[i].len);
			#end
			
			var w = (Math.ceil(tf.textWidth)+1);
			if( w == 1 ) continue;
			var h = (Math.ceil(tf.textHeight)+1);//incorrect on font with big descent ( Arial maj 64px on windows... )
			
			surf += (w+4) * (h+4);
			sizes[i] = { w:w, h:h };
		}
		var side = Math.ceil( Math.sqrt(surf) );
		var width = 1;
		while( side > width )
			width <<= 1;
		
		var height = width;
		while( width * height >> 1 > surf )
			height >>= 1;
		var resize = false;
		
		do {
			var m = new flash.geom.Matrix();
			var x = 0, y = 0, lineH = 0;
			resize = false;
			
			for ( i in 0...allCC.length ) {
				var size = sizes[i];
				if( size == null ) continue;
				var w = size.w;
				var h = size.h;
				
				//add padding
				x += 4;
				
				if( x + w > width ) {
					x = 0;
					y += lineH + 1;
				}
				// no space, resize
				if( y + h > height ) {
					resize = true;
					height <<= 1;
					break;
				}
				m.tx = x - 2;
				m.ty = y - 2;
				// next element
				if( h+4 > lineH ) lineH = h+4;//add some vpad
				x += w + 4;//add some xpad
			}
		} while( resize );
		
		return { width : width, height : height };
	}
	
	public static function deleteFont( fnt:h2d.Font) { 
		for ( k in FONTS.keys())
			if ( FONTS.get(k) == fnt )
				FONTS.remove(k);
				
		for ( k in FONT_ALIASES.keys())
			if ( FONT_ALIASES.get(k) == fnt.name )
				FONT_ALIASES.remove(k);
				
		@:privateAccess fnt.dispose();
	}
	
	
	/**
	 * return s the correcponding array of int
	 */
	static function getUtf8StringAsArray(str:String) {
		var a = [];
		haxe.Utf8.iter( str, function(cc) {
			a.push(cc);
		});
		return a;
	}
	
	/*
	 * returns the corrresponding multi byte index ans length
	 */
	static function isolateUtf8Blocs(codes:Array<Int>) :Array<{pos:Int,len:Int}> {
		var a = [];
		var i = 0;
		var cl = 0;
		for ( cc in codes ) {
			cl = hxd.text.Utf8Tools.getByteLength(cc);
			a.push( { pos:i, len:cl } );
			i += cl;
		}
		
		return a;
	}
	
}
#end
