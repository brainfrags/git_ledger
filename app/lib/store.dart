// 플랫폼별 설정·저장소 (PC/Android = 파일, 웹 = 브라우저 저장소)
export 'store_io.dart' if (dart.library.js_interop) 'store_web.dart';
