/** Runs the h2d layer's tests: haxe tests.hxml */
class TestMain {
	static function main() {
		utest.UTest.run([new H2dTest()]);
	}
}
