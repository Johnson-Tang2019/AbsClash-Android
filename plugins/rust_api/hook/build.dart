import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:flutter_rust_bridge_hooks/flutter_rust_bridge_hooks.dart';
import 'package:setup_hooks/setup_hooks.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (input.userDefines['build_assets'] == false) {
      stdout.writeln('Skipping the Rust build: user-define build_assets=false');
      return;
    }
    await FlutterRustBridgeNativeAssetsBuilder(
      cratePath: _cratePath,
      extraCargoEnvironmentVariables: {
        ..._bindgenEnvironment(input),
        ..._trimmedPathEnvironment(input),
      },
    ).run(input: input, output: output);
  });
}

const _cratePath = 'rust';

Map<String, String> _trimmedPathEnvironment(BuildInput input) {
  if (!input.config.buildCodeAssets) return const {};
  return trimmedPathEnvironment(
    checkoutDir: Directory.fromUri(input.packageRoot.resolve('../..')).path,
    toolchainDir: Directory.fromUri(input.packageRoot.resolve(_cratePath)).path,
    targetTriple: rustTargetTriple(input.config.code),
  );
}

// rquickjs needs a host libclang to generate Android bindings.
Map<String, String> _bindgenEnvironment(BuildInput input) {
  if (!input.config.buildCodeAssets ||
      input.config.code.targetOS != OS.android) {
    return const {};
  }
  final override = Platform.environment['LIBCLANG_PATH'];
  if (override != null && override.isNotEmpty) {
    return _libclangEnvironment(override);
  }
  final compiler = input.config.code.cCompiler?.compiler;
  if (compiler == null) {
    return const {};
  }
  final llvmRoot = File.fromUri(compiler).parent.parent;
  final libraryDirectories = ['lib', 'lib64', if (Platform.isWindows) 'bin'];
  for (final name in libraryDirectories) {
    final directory = Directory(
      '${llvmRoot.path}${Platform.pathSeparator}$name',
    );
    if (directory.existsSync() && directory.listSync().any(_isLibclang)) {
      return _libclangEnvironment(directory.path);
    }
  }
  throw StateError(
    'No host libclang under ${llvmRoot.path}. Set LIBCLANG_PATH to its '
    'directory or file to run bindgen for rquickjs.',
  );
}

Map<String, String> _libclangEnvironment(String path) {
  if (!Platform.isWindows) return {'LIBCLANG_PATH': path};
  final directory = File(path).existsSync() ? File(path).parent.path : path;
  return {
    'LIBCLANG_PATH': path,
    'PATH': '$directory;${Platform.environment['PATH'] ?? ''}',
  };
}

bool _isLibclang(FileSystemEntity entity) {
  return entity.path.split(Platform.pathSeparator).last.startsWith('libclang.');
}
