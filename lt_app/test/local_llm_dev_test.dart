// Manual check of the local LLM with real models; skipped unless LT_MODELS points at a models folder:
//   LT_MODELS=<models-root> flutter test test/local_llm_dev_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_translation/core/ai/ai_router.dart';
import 'package:live_translation/core/ai/gemini.dart';
import 'package:live_translation/core/ai/local_ai.dart';

const sample = '''
[00:05] Đối tác (EN): Okay everyone, let's start. The goal today is to decide the release date for version two.
[00:05] Đối tác (VI): Được rồi mọi người, chúng ta bắt đầu nhé. Mục tiêu hôm nay là quyết định ngày phát hành phiên bản hai.

[00:21] Đối tác (EN): QA found three blocking bugs in the payment module, so we cannot ship on the fifteenth.
[00:21] Đối tác (VI): QA đã tìm thấy ba lỗi nghiêm trọng trong mô-đun thanh toán nên chúng ta không thể phát hành vào ngày mười lăm.

[00:40] Đối tác (EN): I propose we move the release to the twenty second. Priya will fix the payment bugs by Friday.
[00:40] Đối tác (VI): Tôi đề xuất dời ngày phát hành sang ngày hai mươi hai. Priya sẽ sửa các lỗi thanh toán trước thứ Sáu.

[01:02] Đối tác (EN): Agreed. John, please update the customer announcement and send it to marketing by Monday.
[01:02] Đối tác (VI): Đồng ý. John, hãy cập nhật thông báo cho khách hàng và gửi cho bộ phận marketing trước thứ Hai.

[01:30] Đối tác (EN): One more thing, we need a rollback plan documented before the release. Sam will own that.
[01:30] Đối tác (VI): Còn một việc nữa, chúng ta cần có kế hoạch hoàn tác được ghi lại trước khi phát hành. Sam sẽ phụ trách việc đó.
''';

void main() {
  final root = Platform.environment['LT_MODELS'];
  final skip = root == null ? 'set LT_MODELS to run' : null;

  test('local LLM summarises a meeting', () async {
    final ai = LocalAi([root!]);
    final sw = Stopwatch()..start();
    final s = await summarizeLocal(ai.llm, sample);
    // ignore: avoid_print
    print('summary in ${sw.elapsed.inSeconds}s (${ai.llm.modelName}):\n$s');
    ai.dispose();
    expect(s, isNotEmpty);
  }, skip: skip, timeout: const Timeout(Duration(minutes: 10)));

  test('local LLM refines transcript lines as JSON', () async {
    final ai = LocalAi([root!]);
    final sw = Stopwatch()..start();
    final r = await refineLocal(ai.llm, [
      RefineItem(0, 'So today we will discuss about the sprint plan and the dead line for the relies.', 'Vậy hôm nay chúng ta sẽ thảo luận về kế hoạch chạy nước rút và đường chết cho các mối quan hệ.'),
      RefineItem(1, 'Kubernetes cluster is having the high latency issue in the prod environment.', 'Cụm Kubernetes đang gặp vấn đề độ trễ cao trong môi trường sản xuất.'),
    ]);
    // ignore: avoid_print
    print('refine in ${sw.elapsed.inSeconds}s');
    r.forEach((id, v) => print('$id: ${v.original}\n   -> ${v.translation}')); // ignore: avoid_print
    ai.dispose();
    expect(r, isNotEmpty);
  }, skip: skip, timeout: const Timeout(Duration(minutes: 10)));
}
