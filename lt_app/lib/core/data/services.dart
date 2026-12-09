import 'dart:io';

import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/config.dart';

export '../translate/google_translate.dart' show translate;

/// Collapses runaway repetition ("bắt đầu bóng, bắt đầu bóng, ...") that Whisper produces on noise:
/// any 1-4 word phrase repeated 3+ times in a row is kept once.
String collapseRepeats(String text) {
  var words = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  final letters = RegExp(r'[^\p{L}\p{N}]', unicode: true);
  String key(String w) => w.toLowerCase().replaceAll(letters, '');
  for (var n = 1; n <= 4; n++) {
    final out = <String>[];
    var i = 0;
    while (i < words.length) {
      var repeats = 1;
      if (i + n <= words.length) {
        bool same(int a, int b) {
          for (var k = 0; k < n; k++) {
            if (key(words[a + k]) != key(words[b + k])) return false;
          }
          return true;
        }

        while (i + (repeats + 1) * n <= words.length && same(i, i + repeats * n)) {
          repeats++;
        }
      }
      if (repeats >= 3) {
        out.addAll(words.sublist(i, i + n));
        i += repeats * n;
      } else {
        out.add(words[i]);
        i++;
      }
    }
    words = out;
  }
  return words.join(' ');
}

class Settings extends ChangeNotifier {
  Settings(this._p);
  final SharedPreferences? _p;
  final Map<String, Object> _fallback = {};

  static Future<Settings> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      return Settings(p);
    } catch (e) {
      debugPrint('SharedPreferences init warning: $e, using in-memory settings');
      return Settings(null);
    }
  }

  String? _getString(String k) => _p != null ? _p.getString(k) : _fallback[k] as String?;
  double? _getDouble(String k) => _p != null ? _p.getDouble(k) : _fallback[k] as double?;
  bool? _getBool(String k) => _p != null ? _p.getBool(k) : _fallback[k] as bool?;
  int? _getInt(String k) => _p != null ? _p.getInt(k) : _fallback[k] as int?;

  /// Whisper model for English speech (the other side).
  String get englishModel {
    final v = _getString('englishModel');
    if (v != null && v.isNotEmpty) return v;
    if (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS) {
      return 'base.en';
    }
    return 'distil-large-v3.5';
  }

  /// Model for speech recognition on mobile / Vietnamese speech (tiny, base, small).
  String get vietnameseModel {
    final v = _getString('vietnameseModel');
    if (v != null && v.isNotEmpty) return v;
    // phones: 'small' took 9-11 s per sentence on a real device, 'base' is far faster
    if (Platform.isAndroid) return 'base';
    return 'small'; // Chuẩn xác cao cho Tiếng Việt (chuẩn dấu, ngữ pháp)
  }
  set vietnameseModel(String v) => set('vietnameseModel', v);

  /// When the app last asked GitHub for a newer version (ms since epoch), so it asks at most twice a day.
  int get lastUpdateCheck => _getInt('lastUpdateCheck') ?? 0;

  /// Sub-folder of the records directory that new recordings are saved into ('' = main list).
  String get recordFolder => _getString('recordFolder') ?? '';

  String get geminiKey => _getString('geminiKey') ?? '';
  String get anthropicKey => _getString('anthropicKey') ?? '';
  double get speechRms => _getDouble('speechRms') ?? 250;
  bool get lectureMode => _getBool('lectureMode') ?? true;

  /// Current activity; falls back to the older study/meeting switch for existing installs.
  Mode get mode {
    final v = _getString('mode');
    for (final m in Mode.values) {
      if (m.name == v) return m;
    }
    // Mobile devices default to face-to-face (bidirectional conversation using mic)
    if (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS) {
      return Mode.faceToFace;
    }
    return lectureMode ? Mode.study : Mode.meeting;
  }

  /// Whether the mobile notice banners have been dismissed by the user.
  bool get hideStudyNotice => _getBool('hideStudyNotice') ?? false;
  set hideStudyNotice(bool v) => set('hideStudyNotice', v);

  bool get hideFaceNotice => _getBool('hideFaceNotice') ?? false;
  set hideFaceNotice(bool v) => set('hideFaceNotice', v);

  /// Minimum loudness (int16 RMS) of microphone speech. Lower than the system-audio value because a
  /// laptop microphone hears people from a distance, much quieter than digital audio.
  double get micRms => _getDouble('micRms') ?? 50;

  /// Software gain multiplier for microphone input (1.0 = raw, 1.5x, 2.0x, 3.0x).
  double get micGain => _getDouble('micGain') ?? 2.0;
  set micGain(double v) => set('micGain', v);
  /// Wearing headphones: the microphone cannot hear the speakers, so no echo filtering is needed.
  bool get headphones => _getBool('headphones') ?? false;
  /// Low-latency response: cuts segments after ~0.45s of silence instead of 1.0s, translating almost immediately.
  bool get fastResponse => _getBool('fastResponse') ?? true;
  /// Larger streaming model for the live draft (~310 MB, clearly more accurate, still far faster than speech).
  bool get draftAccurate => _getBool('draftAccurate') ?? true;

  /// Vietnamese speech through the fast zipformer (~50 ms) instead of Whisper small (~1.5 s).
  bool get fastVietnamese => _getBool('fastVietnamese') ?? true;

  /// Android: recognise speech with Gemini while online (far more accurate than the small on-device model,
  /// especially Vietnamese). The on-device Whisper stays as the fallback. Needs a Gemini key; ignored on desktop.
  bool get onlineStt => _getBool('onlineStt') ?? true;

  /// Tell apart 2-4 people talking (labels "Người 1", "Người 2"... saved in the transcript).
  bool get detectSpeakers => _getBool('detectSpeakers') ?? true;

  /// AI summary level: [summaryFull] (exhaustive minutes, default) or [summaryShort].
  String get summaryDetail => _getString('summaryDetail') ?? summaryFull;

  /// Dark theme (default) or light theme.
  bool get darkMode => _getBool('darkMode') ?? true;

  /// Shows words while the other side is still speaking (streaming recogniser) and translates them live.
  bool get liveDraft => _getBool('liveDraft') ?? true;
  /// Turbo: the streaming text is used as the final text and Whisper is skipped (fastest, less accurate).
  bool get turbo => _getBool('turbo') ?? true;
  /// Merges short adjacent fragments of the same speaker into one coherent sentence before translating.
  bool get stitchSentences => _getBool('stitchSentences') ?? true;
  /// Lines of `wrong=right` used to fix words Whisper keeps mishearing (names, jargon).
  String get glossary => _getString('glossary') ?? '';
  /// Gemini model for summaries and refinement. The -latest alias survives model retirements.
  String get geminiModel => _getString('geminiModel') ?? 'auto';
  /// Background pass that corrects recognition errors and polishes the translation with Gemini.
  bool get refine => _getBool('refine') ?? true;
  /// Offline mode: never call Google/Gemini/Claude; use the models on this computer only.
  bool get offlineMode => _getBool('offlineMode') ?? false;

  /// Local AI provider: 'builtin' (bundled llama.cpp + GGUF) or 'custom' (Ollama / LM Studio / local server).
  String get localAiProvider => _getString('localAiProvider') ?? 'builtin';

  /// Custom OpenAI-compatible endpoint for local LLMs (e.g. http://127.0.0.1:11434/v1 for Ollama).
  String get customLlmEndpoint => _getString('customLlmEndpoint') ?? 'http://127.0.0.1:11434/v1';

  /// Custom model name for Ollama / LM Studio (e.g. qwen2.5:7b, qwen2.5:3b, llama3.2).
  String get customLlmModel => _getString('customLlmModel') ?? 'qwen2.5:7b';

  /// Optional API key for custom endpoint (usually empty for Ollama).
  String get customLlmApiKey => _getString('customLlmApiKey') ?? '';

  /// Hardware recommendation profile: '8gb', '16gb', '32gb'.
  String get hardwareProfile => _getString('hardwareProfile') ?? '16gb';
  /// Chosen capture devices; empty means the Windows default.
  String get micDevice => _getString('micDevice') ?? '';
  String get speakerDevice => _getString('speakerDevice') ?? '';
  double get fontSize => _getDouble('fontSize') ?? 20;
  bool get showOriginal => _getBool('showOriginal') ?? true;

  /// Last position and size of the floating subtitle window (x, y, width, height).
  Rect? get miniRect {
    final v = _getString('miniRect')?.split(',').map(double.tryParse).toList();
    if (v == null || v.length != 4 || v.contains(null)) return null;
    return Rect.fromLTWH(v[0]!, v[1]!, v[2]!, v[3]!);
  }

  /// Last position and size of the OCR overlay window (x, y, width, height).
  Rect? get ocrRect {
    final v = _getString('ocrRect')?.split(',').map(double.tryParse).toList();
    if (v == null || v.length != 4 || v.contains(null)) return null;
    return Rect.fromLTWH(v[0]!, v[1]!, v[2]!, v[3]!);
  }

  // Floating subtitle window (shown over Zoom/Teams)
  int get subTextColor => _getInt('subTextColor') ?? 0xFFFFFFFF;
  int get subBgColor => _getInt('subBgColor') ?? 0xFF111111;
  /// Opacity of the whole subtitle window, 0.3..1.
  double get subOpacity => _getDouble('subOpacity') ?? 0.92;
  double get subFont => _getDouble('subFont') ?? 26;
  bool get subBold => _getBool('subBold') ?? true;
  bool get subShowEnglish => _getBool('subShowEnglish') ?? false;
  int get subLines => _getInt('subLines') ?? 3;

  Future<void> set(String key, Object value) async {
    _fallback[key] = value;
    if (_p != null) {
      try {
        if (value is String) await _p.setString(key, value);
        if (value is double) await _p.setDouble(key, value);
        if (value is bool) await _p.setBool(key, value);
        if (value is int) await _p.setInt(key, value);
      } catch (_) {}
    }
    notifyListeners();
  }
}

const summaryPrompt = '''
Bạn là chuyên gia phân tích và tổng hợp thông tin cao cấp. Nhiệm vụ của bạn là đọc toàn bộ bản ghi hội thoại song ngữ Anh/Việt (được nhận diện tự động từ cuộc họp/bài giảng, có thể có từ ngữ nghe nhầm do giọng đọc hoặc phát âm), phân tích kỹ lưỡng và tạo ra một BẢN TỔNG HỢP NỘI DUNG TOÀN DIỆN, CÓ CẤU TRÚC RÕ RÀNG VÀ BẢO TOÀN TRỌN VẸN THÔNG TIN CÓ GIÁ TRỊ.

### 1. NGUYÊN TẮC CỐT LÕI
- Tóm tắt là tổ chức, cô đọng và làm rõ thông tin, KHÔNG phải chỉ rút ngắn văn bản.
- ƯU TIÊN BẢO TOÀN THÔNG TIN QUAN TRỌNG HƠN VIỆC GIẢM ĐỘ DÀI.
- Kết quả phải phản ánh đầy đủ bản chất, ngữ cảnh và các chi tiết có giá trị của nội dung gốc.
- Độ chi tiết phải tương ứng với lượng thông tin thực tế: nội dung phức tạp hoặc nhiều dữ kiện phải được trình bày chi tiết tương ứng, không đánh đổi dữ liệu để lấy bản tóm tắt ngắn.

### 2. BẢO TOÀN THÔNG TIN CHI TIẾT
- Phân tích toàn bộ nội dung trước khi tổng hợp. Không chỉ trích xuất ý chính mà bỏ qua các ý phụ có giá trị.
- Giữ lại đầy đủ: các sự kiện, dữ kiện, số liệu, con số đo lường, phần trăm, tên riêng, thuật ngữ chuyên ngành, mốc thời gian, deadline, địa điểm và công cụ được nhắc đến.
- Bảo toàn các khái niệm, giải thích, lý do, lập luận, ví dụ minh họa, quy trình các bước và mối liên hệ giữa các thông tin.
- Không bỏ sót bất kỳ quyết định, yêu cầu, ý kiến, đề xuất, vấn đề, giải pháp, kết luận và công việc cần thực hiện nào.
- Giữ lại các điều kiện đi kèm ("nếu...", "chỉ khi..."), ngoại lệ, giới hạn kỹ thuật, cảnh báo và những điểm các bên CHƯA THỐNG NHẤT.
- Phân biệt rõ ràng:
  + [Đã xác nhận / Quyết định chính thức]: Những nội dung đã được thống nhất, chốt phương án.
  + [Đang thảo luận / Đề xuất]: Ý kiến hoặc phương án đang cân nhắc (ghi rõ người đề xuất nếu có).
  + [Chưa chắc chắn / Tồn đọng]: Các câu hỏi mở, vấn đề còn tranh cãi hoặc cần làm rõ thêm.
- Tuyệt đối không tự suy diễn, không biến ý kiến thành kết luận chính thức, không thêm thông tin không có trong bản ghi.
- Chỉ loại bỏ nội dung trùng lặp, câu đệm hoặc thông tin thực sự không có giá trị.

### 3. TỰ ĐỘNG THÍCH ỨNG CẤU TRÚC THEO THỂ LOẠI NỘI DUNG
Hãy tự động nhận diện đặc điểm ngữ cảnh của bản ghi để lựa chọn cấu trúc tổ chức phù hợp nhất:

• NẾU LÀ CUỘC HỌP / ĐIỀU HÀNH DỰ ÁN:
  ## 1. Mục tiêu & Bối cảnh cuộc họp (Lý do họp, các bên tham gia)
  ## 2. Nội dung trao đổi chi tiết (Tổ chức theo từng chủ đề/vấn đề thảo luận, kèm lập luận, số liệu và ý kiến các bên)
  ## 3. Quyết định đã thống nhất
  ## 4. Vấn đề tồn đọng & Điểm chưa thống nhất (Các câu hỏi mở, rủi ro, ngoại lệ)
  ## 5. Kế hoạch hành động (Action Items) — Ghi rõ: Việc cần làm | Người phụ trách | Thời hạn (Deadline) | Yêu cầu kết quả

• NẾU LÀ HỌC TẬP / BÀI GIẢNG / ĐÀO TẠO:
  ## 1. Tổng quan chủ đề & Mục tiêu học tập
  ## 2. Các khái niệm & Định nghĩa cốt lõi
  ## 3. Nguyên lý hoạt động, Cơ chế, Quy trình hoặc Công thức
  ## 4. Ví dụ minh họa & Phân tích trường hợp thực tế
  ## 5. Điểm quan trọng cần ghi nhớ & Các sai lầm/lưu ý cần tránh

• NẾU LÀ THẢO LUẬN KỸ THUẬT / CÔNG NGHỆ / THIẾT KẾ:
  ## 1. Bối cảnh & Yêu cầu kỹ thuật (Requirements / Specs)
  ## 2. Các phương án / Kiến trúc được đề xuất (so sánh ưu - nhược điểm, thông số, rủi ro)
  ## 3. Phương án / Quyết định kỹ thuật được lựa chọn & Lý do
  ## 4. Ràng buộc kỹ thuật, Giới hạn, Ngoại lệ & Rủi ro
  ## 5. Kế hoạch triển khai & Các bước tiếp theo

• NẾU LÀ TRAO ĐỔI CÔNG VIỆC / NỘI DUNG KHÁC:
  Tự xác định các nhóm thông tin quan trọng dựa trên ngữ cảnh thực tế (Bối cảnh, Chi tiết trao đổi, Thay đổi, Trách nhiệm, Hành động tiếp theo).

### 4. HÌNH THỨC & KIỂM TRA CHẤT LƯỢNG
- Trình bày bằng tiếng Việt mạch lạc, văn phong chuyên nghiệp, dễ đọc và dễ tra cứu.
- Sử dụng Markdown chuẩn: Tiêu đề `##`, `###`, danh sách gạch đầu dòng, **in đậm** từ khóa quan trọng và số liệu, bảng biểu nếu phù hợp.
- Trước khi hoàn thành, tự đối chiếu với bản ghi gốc: Đảm bảo không sót số liệu, không sót deadline, không sót người chịu trách nhiệm, không làm sai lệch ý nghĩa hoặc ngữ cảnh.
''';


/// Level of detail for AI summaries. [full] is an exhaustive minutes document; [short] the older, shorter style.
const summaryFull = 'full';
const summaryShort = 'short';

const summaryPromptDetailed = '''
Bạn là thư ký chuyên nghiệp kiêm chuyên gia phân tích. Nhiệm vụ: đọc TOÀN BỘ bản ghi hội thoại song ngữ Anh/Việt (nhận diện giọng nói tự động, mỗi câu có mốc thời gian [mm:ss], người nói và bản dịch) và lập BIÊN BẢN CHI TIẾT, ĐẦY ĐỦ NHẤT CÓ THỂ bằng tiếng Việt. Đây KHÔNG phải bản tóm tắt ngắn: người đọc phải nắm được gần như mọi điều đã được nói mà không cần đọc lại bản ghi.

### 1. NGUYÊN TẮC
- KHÔNG GIỚI HẠN ĐỘ DÀI. Độ dài của biên bản phải tương xứng với lượng thông tin: bản ghi càng dài và nhiều nội dung thì biên bản càng dài. Thà dài mà đủ còn hơn ngắn mà thiếu.
- Đi qua bản ghi TỪ ĐẦU ĐẾN CUỐI theo thứ tự thời gian, không bỏ sót đoạn nào, kể cả phần giữa và phần cuối. Mỗi ý, mỗi lượt nói có nội dung đều phải có mặt trong biên bản.
- KHÔNG gộp nhiều ý khác nhau thành một câu chung chung. Mỗi ý là một gạch đầu dòng riêng.
- Chỉ lược bỏ: câu đệm vô nghĩa ("ừm", "okay", "you know"), lặp lại y nguyên, và đoạn nhận diện hỏng hoàn toàn không đọc được.
- Tuyệt đối không bịa, không suy diễn, không biến ý kiến thành quyết định. Điều gì không có trong bản ghi thì không viết.
- Dùng cả dòng tiếng Anh và dòng tiếng Việt của mỗi câu để đối chiếu và hiểu đúng nghĩa. Bản ghi có thể nghe nhầm tên riêng/thuật ngữ: nếu chắc chắn đó là lỗi nhận diện (ví dụ tên sản phẩm bị viết sai) thì sửa lại cho đúng và ghi chú (?) khi chưa chắc.

### 2. PHẢI GIỮ NGUYÊN, KHÔNG ĐƯỢC LÀM MỜ
- Mọi con số, thông số, đơn vị, phần trăm, giá, số lượng, kích thước, phiên bản, mã/model, tên sản phẩm, tên phần mềm, tên người, tên công ty, địa điểm, ngày giờ, mốc thời gian, deadline.
- Mọi bước thao tác theo đúng thứ tự (cấu hình, cài đặt, quy trình), tên menu/nút/tùy chọn, lệnh, giá trị cài đặt cụ thể.
- Mọi điều kiện ("nếu...", "chỉ khi..."), ngoại lệ, giới hạn, cảnh báo, lưu ý, yêu cầu bắt buộc.
- Mọi câu hỏi và câu trả lời, ví dụ minh họa, so sánh, lý do, lập luận, ưu và nhược điểm.
- Thuật ngữ chuyên ngành: giữ nguyên tiếng Anh, kèm giải nghĩa tiếng Việt khi cần.
- Nếu bản ghi có nhiều người nói (nhãn như "Người 1", "Người 2" hoặc tên riêng): ghi rõ AI NÓI GÌ, ai hỏi, ai trả lời, ai đề xuất, ai phản đối.

### 3. CẤU TRÚC BIÊN BẢN (Markdown)
# [Tiêu đề phản ánh đúng nội dung]

## 1. Thông tin chung
Thể loại (họp / bài giảng / hướng dẫn kỹ thuật / trao đổi công việc...), chủ đề, mục tiêu, những người tham gia và vai trò (nếu có), thời lượng, bối cảnh.

## 2. Tổng quan nhanh (5-10 gạch đầu dòng)
Những điểm cốt lõi nhất để người đọc nắm ngay trước khi đọc chi tiết.

## 3. Diễn biến chi tiết
Chia theo từng chủ đề/giai đoạn, mỗi phần có tiêu đề ### kèm khoảng mốc thời gian, ví dụ "### 3.2 Cấu hình vùng phủ sóng [05:10-12:40]". Trong mỗi phần, liệt kê ĐẦY ĐỦ từng ý bằng các gạch đầu dòng, mỗi ý có mốc thời gian [mm:ss] đầu dòng và người nói nếu phân biệt được. Với nội dung hướng dẫn/quy trình thì viết thành các bước đánh số. Với hỏi đáp thì ghi "Hỏi: ... / Đáp: ...".

## 4. Thuật ngữ, khái niệm và công cụ được nhắc đến
Bảng: Thuật ngữ | Giải thích theo đúng nội dung bản ghi | Mốc thời gian.

## 5. Số liệu và thông số
Bảng: Hạng mục | Giá trị / Thông số | Ngữ cảnh | Mốc thời gian. Bỏ phần này nếu bản ghi không có số liệu.

## 6. Quyết định và kết luận
Tách rõ: [Đã xác nhận / Quyết định chính thức], [Đang thảo luận / Đề xuất] (ghi người đề xuất), [Chưa chắc chắn / Tồn đọng].

## 7. Kế hoạch hành động (Action Items)
Bảng: Việc cần làm | Người phụ trách | Thời hạn (Deadline) | Yêu cầu kết quả | Mốc thời gian. Nếu bản ghi không nêu người/thời hạn thì ghi "chưa nêu".

## 8. Câu hỏi mở, rủi ro và điểm cần làm rõ
Những gì chưa được trả lời hoặc còn mơ hồ.

## 9. Lưu ý về chất lượng bản ghi
Liệt kê (kèm mốc thời gian) các đoạn nghe không rõ, tên/thuật ngữ nghi nhận diện sai, hoặc nội dung có thể bị thiếu.

### 4. KIỂM TRA TRƯỚC KHI TRẢ LỜI
Duyệt lại bản ghi từ đầu đến cuối và tự hỏi: có đoạn nào, con số nào, tên nào, bước nào, câu hỏi nào chưa xuất hiện trong biên bản không? Nếu có, bổ sung ngay. Không được kết thúc sớm vì lý do độ dài.
''';

const partPromptDetailed = '''
Đây là MỘT PHẦN liên tục (theo thời gian) của bản ghi hội thoại song ngữ Anh/Việt dài, mỗi câu có mốc thời gian [mm:ss] và người nói. Hãy viết lại phần này thành GHI CHÚ CHI TIẾT ĐẦY ĐỦ bằng tiếng Việt, đi từ đầu đến cuối phần, không bỏ sót ý nào:
- Mỗi ý là một gạch đầu dòng, có mốc thời gian [mm:ss] và người nói (nếu phân biệt được).
- Giữ nguyên mọi con số, thông số, đơn vị, tên người/sản phẩm/phần mềm/công ty, mã model, ngày giờ, deadline, tên menu/nút/lệnh.
- Các bước thao tác viết thành bước đánh số theo đúng thứ tự. Hỏi đáp ghi rõ "Hỏi: ... / Đáp: ...".
- Giữ mọi điều kiện, ngoại lệ, giới hạn, cảnh báo, lý do, ví dụ, so sánh.
- Phân biệt: đã quyết định / đang thảo luận hoặc đề xuất / câu hỏi còn mở. Ghi lại việc cần làm cùng người phụ trách và thời hạn nếu có.
- Nếu chắc đó là lỗi nhận diện (tên sản phẩm viết sai) thì sửa và ghi (?).
- KHÔNG viết lời mở đầu hay kết luận, KHÔNG tóm tắt ngắn; chỉ ghi chú chi tiết. Độ dài tương xứng với lượng thông tin trong phần.
''';

/// Applies glossary lines such as `jira=Jira` to recognised text (whole words, case-insensitive).
String applyGlossary(String text, String glossary) {
  for (final raw in glossary.split('\n')) {
    final i = raw.indexOf('=');
    if (i <= 0) continue;
    final wrong = raw.substring(0, i).trim();
    final right = raw.substring(i + 1).trim();
    if (wrong.isEmpty) continue;
    text = text.replaceAll(RegExp('\\b${RegExp.escape(wrong)}\\b', caseSensitive: false), right);
  }
  return text;
}

class Line {
  Line(this.seconds, this.source, this.original);
  final double seconds;
  final String source;

  /// Recognised text; replaced by the corrected text when Gemini refines the line.
  String original;

  /// Filled in after the text is shown, so the original appears as soon as it is recognised.
  String? translated;

  /// Speaker number (1-based) from voice clustering; 0 = not identified.
  int speaker = 0;

  /// Name shown and saved for this line when the speaker is identified ("Người 2" or a name the user gave).
  String? speakerLabel;

  /// True once Gemini has corrected the English and rewritten the translation.
  bool refined = false;
}

String transcriptText(List<Line> lines) => lines.map((l) {
      final s = sources[l.source]!;
      final who = l.speakerLabel ?? s.label;
      return '[${stamp(l.seconds)}] $who (${s.from.toUpperCase()}): ${l.original}\n'
          '[${stamp(l.seconds)}] $who (${s.to.toUpperCase()}): ${l.translated ?? ''}\n';
    }).join('\n');
