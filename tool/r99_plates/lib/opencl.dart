// The dozen functions of OpenCL that `gpu.dart` needs. The library comes with
// the driver of the graphics card, so there is nothing to install or to build.
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

typedef _P = Pointer<Void>;
typedef _Ids = Pointer<Pointer<Void>>;

final DynamicLibrary _c = Platform.isWindows
    ? DynamicLibrary.open('ucrtbase.dll')
    : DynamicLibrary.process();
final _P Function(int, int) _calloc = _c
    .lookupFunction<_P Function(Size, Size), _P Function(int, int)>('calloc');
final void Function(_P) _free = _c
    .lookupFunction<Void Function(_P), void Function(_P)>('free');

final DynamicLibrary _cl = DynamicLibrary.open(
  Platform.isWindows
      ? 'OpenCL.dll'
      : Platform.isMacOS
      ? '/System/Library/Frameworks/OpenCL.framework/OpenCL'
      : 'libOpenCL.so.1',
);

final _platforms = _cl
    .lookupFunction<
      Int32 Function(Uint32, _Ids, Pointer<Uint32>),
      int Function(int, _Ids, Pointer<Uint32>)
    >('clGetPlatformIDs');
final _devices = _cl
    .lookupFunction<
      Int32 Function(_P, Uint64, Uint32, _Ids, Pointer<Uint32>),
      int Function(_P, int, int, _Ids, Pointer<Uint32>)
    >('clGetDeviceIDs');
final _deviceInfo = _cl
    .lookupFunction<
      Int32 Function(_P, Uint32, Size, _P, Pointer<Size>),
      int Function(_P, int, int, _P, Pointer<Size>)
    >('clGetDeviceInfo');
final _context = _cl
    .lookupFunction<
      _P Function(_P, Uint32, _Ids, _P, _P, Pointer<Int32>),
      _P Function(_P, int, _Ids, _P, _P, Pointer<Int32>)
    >('clCreateContext');
final _queue = _cl
    .lookupFunction<
      _P Function(_P, _P, Uint64, Pointer<Int32>),
      _P Function(_P, _P, int, Pointer<Int32>)
    >('clCreateCommandQueue');
final _program = _cl
    .lookupFunction<
      _P Function(_P, Uint32, _Ids, Pointer<Size>, Pointer<Int32>),
      _P Function(_P, int, _Ids, Pointer<Size>, Pointer<Int32>)
    >('clCreateProgramWithSource');
final _build = _cl
    .lookupFunction<
      Int32 Function(_P, Uint32, _Ids, _P, _P, _P),
      int Function(_P, int, _Ids, _P, _P, _P)
    >('clBuildProgram');
final _buildInfo = _cl
    .lookupFunction<
      Int32 Function(_P, _P, Uint32, Size, _P, Pointer<Size>),
      int Function(_P, _P, int, int, _P, Pointer<Size>)
    >('clGetProgramBuildInfo');
final _kernel = _cl
    .lookupFunction<
      _P Function(_P, _P, Pointer<Int32>),
      _P Function(_P, _P, Pointer<Int32>)
    >('clCreateKernel');
final _buffer = _cl
    .lookupFunction<
      _P Function(_P, Uint64, Size, _P, Pointer<Int32>),
      _P Function(_P, int, int, _P, Pointer<Int32>)
    >('clCreateBuffer');
final _argument = _cl
    .lookupFunction<
      Int32 Function(_P, Uint32, Size, _P),
      int Function(_P, int, int, _P)
    >('clSetKernelArg');
final _write = _cl
    .lookupFunction<
      Int32 Function(_P, _P, Uint32, Size, Size, _P, Uint32, _P, _P),
      int Function(_P, _P, int, int, int, _P, int, _P, _P)
    >('clEnqueueWriteBuffer');
final _read = _cl
    .lookupFunction<
      Int32 Function(_P, _P, Uint32, Size, Size, _P, Uint32, _P, _P),
      int Function(_P, _P, int, int, int, _P, int, _P, _P)
    >('clEnqueueReadBuffer');
final _run = _cl
    .lookupFunction<
      Int32 Function(
        _P,
        _P,
        Uint32,
        Pointer<Size>,
        Pointer<Size>,
        Pointer<Size>,
        Uint32,
        _P,
        _P,
      ),
      int Function(
        _P,
        _P,
        int,
        Pointer<Size>,
        Pointer<Size>,
        Pointer<Size>,
        int,
        _P,
        _P,
      )
    >('clEnqueueNDRangeKernel');
final _finish = _cl.lookupFunction<Int32 Function(_P), int Function(_P)>(
  'clFinish',
);
final _release = _cl.lookupFunction<Int32 Function(_P), int Function(_P)>(
  'clReleaseMemObject',
);

void _check(int code, String what) {
  if (code != 0) throw StateError('$what failed: $code');
}

/// Zeroed memory outside of Dart, which has to be freed.
Pointer<T> memory<T extends NativeType>(int bytes) {
  final p = _calloc(bytes, 1);
  return p == nullptr ? throw StateError('no memory') : p.cast();
}

void letGo(Pointer p) => _free(p.cast());

/// Memory on the card.
class CardBuffer {
  CardBuffer._(this._at, this.bytes);
  final Pointer<Void> _at;
  final int bytes;
}

/// The first graphics card, with a program of one kernel.
class Card {
  Card(String source, String kernel, {String options = ''}) {
    final n = memory<Uint32>(4), one = memory<Pointer<Void>>(8);
    final code = memory<Int32>(4), size = memory<Size>(8);
    _check(_platforms(0, nullptr, n), 'clGetPlatformIDs');
    final all = memory<Pointer<Void>>(8 * n.value);
    final count = n.value;
    _check(_platforms(count, all, n), 'clGetPlatformIDs');
    const gpu = 4;
    var found = false;
    for (var i = 0; i < count && !found; i++) {
      found = _devices(all[i], gpu, 1, one, n) == 0 && n.value > 0;
    }
    if (!found) throw StateError('no graphics card for OpenCL');
    _device = one.value;
    _ctx = _context(nullptr, 1, one, nullptr, nullptr, code);
    _check(code.value, 'clCreateContext');
    _q = _queue(_ctx, _device, 0, code);
    _check(code.value, 'clCreateCommandQueue');

    final text = _text(source),
        texts = memory<Pointer<Void>>(8)..value = text.cast();
    size.value = utf8.encode(source).length;
    final program = _program(_ctx, 1, texts, size, code);
    _check(code.value, 'clCreateProgramWithSource');
    final how = _text(options);
    final built = _build(program, 1, one, how.cast(), nullptr, nullptr);
    const log = 0x1183;
    _buildInfo(program, _device, log, 0, nullptr, size);
    final said = memory<Uint8>(size.value + 1);
    _buildInfo(program, _device, log, size.value, said.cast(), nullptr);
    this.log = _string(said);
    if (built != 0) throw StateError('clBuildProgram: $built\n${this.log}');
    final name = _text(kernel);
    _k = _kernel(program, name.cast(), code);
    _check(code.value, 'clCreateKernel');
    for (final p in [n, one, code, size, all, text, texts, how, said, name]) {
      letGo(p);
    }
  }

  late final Pointer<Void> _device, _ctx, _q, _k;

  /// What the compiler said.
  late final String log;

  static Pointer<Uint8> _text(String s) {
    final bytes = utf8.encode(s), p = memory<Uint8>(bytes.length + 1);
    p.asTypedList(bytes.length).setAll(0, bytes);
    return p;
  }

  static String _string(Pointer<Uint8> p) {
    final bytes = <int>[];
    for (var i = 0; p[i] != 0; i++) {
      bytes.add(p[i]);
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  String get name {
    final p = memory<Uint8>(256);
    _check(_deviceInfo(_device, 0x102B, 255, p.cast(), nullptr), 'the name');
    final s = _string(p);
    letGo(p);
    return s;
  }

  CardBuffer buffer(int bytes) {
    final code = memory<Int32>(4);
    final b = _buffer(_ctx, 1, bytes < 4 ? 4 : bytes, nullptr, code);
    _check(code.value, 'clCreateBuffer of $bytes');
    letGo(code);
    return CardBuffer._(b, bytes);
  }

  void free(CardBuffer b) => _check(_release(b._at), 'clReleaseMemObject');

  /// Copies [bytes] bytes from [from] to the card.
  void send(CardBuffer to, Pointer from, int bytes) => _check(
    _write(_q, to._at, 1, 0, bytes, from.cast(), 0, nullptr, nullptr),
    'clEnqueueWriteBuffer',
  );

  void sendList(CardBuffer to, TypedData list) {
    final bytes = list.buffer.asUint8List(
      list.offsetInBytes,
      list.lengthInBytes,
    );
    if (bytes.isEmpty) return;
    final p = memory<Uint8>(bytes.length);
    p.asTypedList(bytes.length).setAll(0, bytes);
    send(to, p, bytes.length);
    letGo(p);
  }

  /// A new buffer with [list] in it.
  CardBuffer hold(TypedData list) {
    final b = buffer(list.lengthInBytes);
    sendList(b, list);
    return b;
  }

  void fetch(CardBuffer from, Pointer to, int bytes) => _check(
    _read(_q, from._at, 1, 0, bytes, to.cast(), 0, nullptr, nullptr),
    'clEnqueueReadBuffer',
  );

  /// Sets the arguments: buffers, `int`s, `double`s as floats, and lists of
  /// four numbers.
  void arguments(List<Object> values) {
    final p = memory<Uint8>(16);
    for (final (i, v) in values.indexed) {
      final bytes = switch (v) {
        CardBuffer() => () {
          p.cast<Pointer<Void>>().value = v._at;
          return 8;
        }(),
        int() => () {
          p.cast<Int32>().value = v;
          return 4;
        }(),
        double() => () {
          p.cast<Float>().value = v;
          return 4;
        }(),
        [final double a, final double b, final double c, final double d] => () {
          p.cast<Float>().asTypedList(4).setAll(0, [a, b, c, d]);
          return 16;
        }(),
        _ => throw ArgumentError('$v'),
      };
      _check(_argument(_k, i, bytes, p.cast()), 'clSetKernelArg $i');
    }
    letGo(p);
  }

  /// Runs the kernel for a part of the picture and waits for it.
  void run(int left, int top, int wide, int high) {
    final from = memory<Size>(16), size = memory<Size>(16);
    from[0] = left;
    from[1] = top;
    size[0] = wide;
    size[1] = high;
    _check(
      _run(_q, _k, 2, from, size, nullptr, 0, nullptr, nullptr),
      'clEnqueueNDRangeKernel',
    );
    _check(_finish(_q), 'clFinish');
    letGo(from);
    letGo(size);
  }
}
