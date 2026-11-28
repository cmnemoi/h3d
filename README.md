# h3d, rockfaller branch

[delahee's h3d](https://github.com/delahee/h3d) (Stage3D, by Nicolas Cannasse and David Elahee), at the commit Motion-Twin's
Rockfaller Journey was built with (`59f9205`), plus a JS backend for `h2d`: the same API, drawn by [PixiJS](https://pixijs.com) 6.

- **Flash**: unchanged. Every change is under `#if (js || interp)`; the Flash build of a game compiles to the same SWF.
- **JS**: `h2d` records draw commands (`h2d.RenderContext`), shown by `h2d.pixi.PixiRenderer`. Add `-lib pixijs`
  ([cmnemoi/pixi-haxe](https://github.com/cmnemoi/pixi-haxe)) and load `pixi.min.js` 6.0.2 before your code.
- **`--interp`**: the same layer, without PixiJS, for unit tests.
- Tests: `haxe tests.hxml` (utest, compiled to JS, run by Node). Spec: [`docs/h2d-on-pixijs.md`](docs/h2d-on-pixijs.md).
- `extraParams.hxml` calls `FlashDefaults.install()`: in JS and `--interp`, Int, Float and Bool fields left unset get Flash's
  0 and false instead of `undefined` or `null`.

Haxe 3D Engine
=========

A lightweight 3D Engine for Haxe.

Cross-platform Engine
-------------

h3d supports flash and openfl enabled target va GL (js is untested). This is the motion-twin branch, it has diverged from original but we plan to backmerge.

Among improvements : 
hw morph animations
better cpp memory access
improved 2d with bounds, skew, full TRS spriteBatch and filters.

This engine requires openfl to build & run feel free to contact us if need be !

In order to setup the engine, you can do :

> var engine = new h3d.Engine();
> engine.onReady = startMyApp;
> engine.init();

Then in your render loop you can do :

> engine.begin();
> ... render objects ...
> engine.end()

Objects can be created using a combination of a `h3d.mat.Material` (shader and blendmode) and `h3d.prim.Primitive` (geometry).

You can look at available examples in `samples` directory. The real_world example should give you every bit of hints you need.

2D GPU Engine
-------------

The `h2d` package contains classes that provides a complete 2D API that is built on top of `h3d`, and is then GPU accelerated.

It contains an object hierarchy which base class is `h2d.Sprite` and root is `h2d.Scene`

