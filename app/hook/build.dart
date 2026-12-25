import 'package:hooks/hooks.dart';
import 'package:native_toolchain_rust/native_toolchain_rust.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    await const RustBuilder(
      assetName: 'src/engine.dart',
      cratePath: '../crates/shade-ffi',
    ).run(input: input, output: output);
  });
}
