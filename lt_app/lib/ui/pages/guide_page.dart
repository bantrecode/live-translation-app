import 'dart:io';

import 'package:flutter/material.dart';

import '../theme/theme.dart';

/// In-app user guide: quick start first, then one short section per feature, then fixes for common problems.
/// Wording is for someone who has never seen the app, so it names buttons exactly as they appear.
class GuidePage extends StatelessWidget {
  const GuidePage({super.key, this.onOpenSettings});
  final VoidCallback? onOpenSettings;

  bool get _pc => Platform.isWindows;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(padding: const EdgeInsets.all(20), children: [
          Text('Hướng dẫn sử dụng', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 4),
          Text('Đọc phần "Bắt đầu nhanh" là đủ để dùng. Các mục bên dưới bấm vào để xem khi cần.', style: TextStyle(color: cs.outline)),
          const SizedBox(height: 16),
          _quickStart(context),
          const SizedBox(height: 12),
          _group(context, 'Dịch trực tiếp', [
            _Topic(Icons.tune, 'Chọn chế độ nào?', _pc ? _modesPc : _modesPhone),
            _Topic(Icons.mic_none, 'Nói và đọc phụ đề', _liveUse),
            if (_pc) const _Topic(Icons.picture_in_picture_alt_outlined, 'Phụ đề nổi trên Zoom / Teams', _miniSubtitle),
            if (_pc) const _Topic(Icons.document_scanner_outlined, 'Dịch khung chat bằng OCR', _ocr),
            const _Topic(Icons.groups_outlined, 'Tách người nói', _speakers),
          ]),
          _group(context, 'Quản lý bản ghi', [
            const _Topic(Icons.folder_outlined, 'Gom bản ghi vào thư mục (ví dụ Netgear, Dante)', _folders),
            const _Topic(Icons.search, 'Tìm trong mọi bản ghi', _search),
            const _Topic(Icons.ios_share, 'Xuất Word, Markdown, phụ đề', _export),
            const _Topic(Icons.archive_outlined, 'Sao lưu và chuyển sang máy khác', _backup),
          ]),
          _group(context, 'Tự học từ bản ghi', [
            const _Topic(Icons.auto_awesome, 'Tóm tắt và biên bản chi tiết', _summary),
            const _Topic(Icons.school_outlined, 'Học tập: từ vựng, bài học, thẻ ôn, trắc nghiệm', _study),
            const _Topic(Icons.spellcheck, 'Từ điển riêng cho từng thư mục', _glossary),
            const _Topic(Icons.auto_stories_outlined, 'Tóm tắt cả thư mục thành một tài liệu', _folderSummary),
            const _Topic(Icons.route_outlined, 'Quy trình tự học hiệu quả gợi ý', _studyFlow),
          ]),
          _group(context, 'Cài đặt và bảo trì', [
            const _Topic(Icons.key_outlined, 'Lấy Gemini API key miễn phí', _gemini),
            const _Topic(Icons.cloud_off_outlined, 'Dùng khi không có mạng (offline)', _offline),
            _Topic(Icons.memory, 'Chọn mô hình hợp với máy của bạn', _hardware, action: onOpenSettings == null ? null : ('Mở Cài đặt', onOpenSettings!)),
            _Topic(Icons.system_update_alt, 'Cập nhật bản mới', _update, action: onOpenSettings == null ? null : ('Mở Cài đặt', onOpenSettings!)),
          ]),
          _group(context, 'Gặp sự cố?', [
            const _Topic(Icons.hearing_disabled_outlined, 'Không thấy chữ hiện ra', _noText),
            const _Topic(Icons.translate, 'Dịch sai hoặc sai thuật ngữ', _wrongTerms),
            const _Topic(Icons.speed, 'Chữ hiện chậm hoặc máy bị giật', _slow),
            const _Topic(Icons.help_outline, 'Cần nhờ người khác hỗ trợ', _support),
          ]),
          const SizedBox(height: 8),
          Text(
            'Âm thanh được nhận diện ngay trên máy và không bị gửi đi. Chỉ phần chữ được gửi tới Google để dịch '
            '(và tới Gemini/Claude khi bạn bấm Tóm tắt hoặc Học tập, nếu bạn đã nhập key).',
            style: TextStyle(color: cs.outline, fontSize: 12),
          ),
        ]),
      ),
    );
  }

  Widget _quickStart(BuildContext context) {
    final steps = _pc
        ? const [
            ('Chọn chế độ', 'Ở màn hình Trực tiếp chọn Học (xem video, nghe giảng), Họp online hoặc Gặp mặt.'),
            ('Chọn thư mục lưu', 'Bấm ô cạnh nút micro (ban đầu ghi "Chung"), chọn hoặc tạo thư mục như "Netgear".'),
            ('Bấm nút micro tròn', 'Mở bài giảng hoặc cuộc họp lên. Chữ và bản dịch hiện ngay khi người ta nói. Lần đầu app tải mô hình, cần có mạng.'),
            ('Bấm nút dừng', 'Bản ghi tự lưu. Vào tab Bản ghi để tóm tắt, tìm kiếm và tạo tài liệu học.'),
          ]
        : const [
            ('Chọn chế độ', 'Phần lớn dùng Gặp mặt: đặt điện thoại gần người nói, app tự nhận Anh hay Việt.'),
            ('Chọn thư mục lưu', 'Bấm ô cạnh nút micro, chọn hoặc tạo thư mục.'),
            ('Bấm nút micro tròn', 'Cho phép dùng micro khi được hỏi. Lần đầu app tải mô hình, cần có mạng.'),
            ('Bấm nút dừng', 'Bản ghi tự lưu. Vào tab Bản ghi để tóm tắt và tạo tài liệu học.'),
          ];
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: brandGradient,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Bắt đầu nhanh trong 4 bước', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 17)),
        const SizedBox(height: 12),
        for (var i = 0; i < steps.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CircleAvatar(radius: 13, backgroundColor: Colors.white, child: Text('${i + 1}', style: const TextStyle(color: brandA, fontWeight: FontWeight.w800, fontSize: 13))),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(steps[i].$1, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                  Text(steps[i].$2, style: const TextStyle(color: Colors.white, height: 1.35, fontSize: 13)),
                ]),
              ),
            ]),
          ),
      ]),
    );
  }

  Widget _group(BuildContext context, String title, List<_Topic> topics) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 6),
            child: Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          ),
          Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              for (var i = 0; i < topics.length; i++) ...[
                if (i > 0) const Divider(height: 1),
                topics[i],
              ],
            ]),
          ),
        ]),
      );
}

class _Topic extends StatelessWidget {
  const _Topic(this.icon, this.title, this.steps, {this.action});
  final IconData icon;
  final String title;
  final List<String> steps; // lines starting with "• " are bullets, others are paragraphs
  final (String, VoidCallback)? action;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        leading: Icon(icon, color: cs.primary),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in steps)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: line.startsWith('• ')
                  ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('•  '),
                      Expanded(child: Text(line.substring(2), style: const TextStyle(height: 1.4))),
                    ])
                  : Text(line, style: const TextStyle(height: 1.4)),
            ),
          if (action != null)
            Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: action!.$2, icon: const Icon(Icons.arrow_forward, size: 16), label: Text(action!.$1))),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- content

const _modesPc = [
  '• Học: nghe âm thanh phát ra từ máy (YouTube, bài giảng video, Zoom). Chỉ dịch tiếng Anh sang tiếng Việt. Dùng khi bạn chỉ nghe, không nói.',
  '• Họp online: nghe âm thanh máy (đối tác) và micro của bạn. Đối tác nói Anh thì dịch ra Việt, bạn nói Việt thì dịch ra Anh. Nên đeo tai nghe để micro không thu lại tiếng loa.',
  '• Gặp mặt: chỉ dùng micro, đặt máy giữa hai người cách khoảng 0,5 đến 1 mét. App tự nhận Anh hay Việt và dịch hai chiều.',
];

const _modesPhone = [
  '• Gặp mặt (khuyên dùng): đặt điện thoại gần người nói. App tự nhận Anh hay Việt và dịch hai chiều.',
  'Android không cho app thu âm thanh phát ra từ ứng dụng khác, nên điện thoại chủ yếu dùng micro. Muốn dịch video, hãy phát ra loa ngoài và đặt điện thoại gần loa.',
];

const _liveUse = [
  '• Chữ đang nói hiện ngay, câu hoàn chỉnh thay thế sau khi người nói ngắt câu.',
  '• Nút tạm dừng cạnh nút dừng: dùng khi nghỉ giải lao để bản ghi không bị chèn chữ thừa.',
  '• Thanh Loa và Mic nhảy khi có tiếng. Nếu không nhảy là máy chưa thu được âm thanh, xem mục "Không thấy chữ hiện ra".',
  '• Chỉnh cỡ chữ và bật/tắt hiện bản gốc ngay trên màn hình Trực tiếp.',
];

const _miniSubtitle = [
  'Phụ đề nổi là một cửa sổ nhỏ luôn nằm trên cùng, đặt ngay dưới khung video Zoom/Teams để bạn đọc mà không phải chuyển cửa sổ.',
  '• Bấm biểu tượng Phụ đề nổi ở màn hình Trực tiếp. Kéo cửa sổ tới vị trí bạn muốn, app nhớ vị trí cho lần sau.',
  '• Đổi màu chữ, màu nền, cỡ chữ, độ trong suốt ở Cài đặt, mục "Phụ đề nổi trên Zoom".',
];

const _ocr = [
  'Dùng khi người khác gõ tiếng Anh vào khung chat của Zoom/Teams và bạn muốn dịch.',
  '• Bấm biểu tượng OCR Màn hình, rồi kéo chọn vùng khung chat.',
  '• App đọc chữ trong vùng đó và dịch liên tục. Muốn thôi thì bấm lại biểu tượng.',
];

const _speakers = [
  'App phân biệt 2 đến 4 người nói bằng giọng, hiện thành Người 1, Người 2...',
  '• Có thể đổi tên (ví dụ "Thầy Nam") và tên được lưu vào bản ghi.',
  '• Hoạt động tốt nhất khi mỗi người nói cách nhau vài câu. Hai người nói chồng lên nhau thì có thể bị nhầm.',
];

const _folders = [
  'Mỗi khoá học hoặc khách hàng nên có một thư mục riêng.',
  '• Trước khi ghi: bấm ô cạnh nút micro ở màn hình Trực tiếp, chọn thư mục có sẵn hoặc "Thư mục mới…". Bản ghi tự lưu vào đó. App nhớ lựa chọn cho các lần sau.',
  '• Sau khi ghi: vào Bản ghi, bấm dấu ⋮ của một bản ghi, chọn "Chuyển vào thư mục…".',
  '• Bấm vào tên thư mục để mở. Dấu ⋮ của thư mục cho phép đổi tên hoặc xoá. Xoá thư mục không làm mất bản ghi, chúng được đưa ra danh sách chung.',
];

const _search = [
  'Ô tìm kiếm nằm ở đầu màn hình Bản ghi.',
  '• Gõ một hay nhiều từ, ví dụ "VLAN" hoặc "dante controller". Bản ghi phải chứa đủ các từ, thứ tự nào cũng được.',
  '• Không cần gõ dấu: "cau hinh" vẫn tìm ra "cấu hình". Không phân biệt chữ hoa, chữ thường.',
  '• Bấm vào kết quả để mở đúng bản ghi và thư mục chứa nó.',
];

const _export = [
  'Mở một bản ghi, bấm dấu ⋮ ở góc trên.',
  '• Xuất Word (.docx): gồm tóm tắt và toàn bộ nội dung hai ngôn ngữ.',
  '• Xuất Markdown (.md): dùng cho Notion, Obsidian.',
  '• Xuất phụ đề (.srt): đặt cạnh video để xem lại có phụ đề.',
  'File xuất nằm cạnh bản ghi; bấm "Mở thư mục" trên thông báo để tới đó.',
];

const _backup = [
  'Ở màn hình Bản ghi (ngoài thư mục) có các nút:',
  '• Mở thư mục bản ghi: xem file thật trên máy.',
  '• Sao lưu (zip): nén toàn bộ bản ghi, tóm tắt, tài liệu học và từ điển thành một file zip.',
  '• Khôi phục: chép file zip sang máy mới, bấm nút này rồi dán đường dẫn file. Bản ghi nào đã có sẽ được giữ nguyên, chỉ thêm bản còn thiếu.',
  'Nên sao lưu trước khi cài lại Windows hoặc đổi máy.',
];

const _summary = [
  'Mở bản ghi rồi bấm "Tóm tắt bằng AI".',
  '• Chi tiết đầy đủ: biên bản dài, giữ số liệu, tên và từng bước. Hợp với bài giảng kỹ thuật.',
  '• Ngắn gọn: vài đoạn ý chính.',
  'Cần Gemini key (miễn phí), Claude key, hoặc AI chạy trên máy. Xem mục "Lấy Gemini API key miễn phí".',
];

const _study = [
  'Mở bản ghi, bấm "Học tập ▾" cạnh nút Tóm tắt rồi chọn:',
  '• Từ vựng chuyên ngành: thuật ngữ tiếng Anh kèm nghĩa, giải thích, ví dụ lấy từ bài giảng, gom theo nhóm.',
  '• Bài học chi tiết: bài giảng viết lại như giáo trình, có mục tiêu, giải thích, ví dụ, lỗi hay gặp.',
  '• Thẻ ôn tập hỏi - đáp: tự kiểm tra. Nút "Xuất cho Anki" tạo file để nhập vào Anki (File > Import).',
  '• Trắc nghiệm: 10 câu có đáp án và giải thích.',
  '• Tóm tắt 1 trang: đọc nhanh trước buổi họp hoặc kỳ thi.',
  'Mỗi tài liệu lưu cạnh bản ghi và hiện thành khối bấm mở ngay dưới nút. Muốn làm lại thì chọn lại loại đó. Gemini hoặc Claude cho kết quả tốt nhất; AI chạy trên máy yếu hơn, nhất là trắc nghiệm.',
];

const _glossary = [
  'Giúp app viết đúng tên thiết bị, giao thức, thuật ngữ của từng lĩnh vực.',
  '• Mở một thư mục, bấm biểu tượng kiểm tra chính tả.',
  '• Mỗi dòng một từ dạng sai=đúng, ví dụ  dante control=Dante Controller',
  '• Áp dụng cho các lần ghi sau, khi bạn chọn đúng thư mục đó, cộng thêm từ điển chung ở Cài đặt.',
];

const _folderSummary = [
  'Gộp mọi buổi trong một thư mục thành một tài liệu ôn tập duy nhất.',
  '• Mở thư mục, bấm biểu tượng quyển sách.',
  '• Kết quả hiện ngay và lưu thành _Tong_hop.summary.md trong thư mục đó.',
];

const _studyFlow = [
  '1. Trước buổi học: mở "Tóm tắt 1 trang" của buổi trước để nhớ lại.',
  '2. Trong buổi học: ghi vào đúng thư mục, đọc phụ đề, đừng cố ghi chép.',
  '3. Ngay sau buổi: tạo "Từ vựng chuyên ngành" và đọc lướt. Thêm các từ hay sai vào từ điển của thư mục.',
  '4. Trong tuần: tạo "Thẻ ôn tập", xuất sang Anki và ôn mỗi ngày vài phút.',
  '5. Cuối khoá: dùng "Trắc nghiệm" để tự kiểm tra, và "Tóm tắt cả thư mục" để có tài liệu ôn tổng.',
];

const _gemini = [
  '1. Vào aistudio.google.com/apikey và đăng nhập tài khoản Google.',
  '2. Bấm "Create API key", sao chép chuỗi key.',
  '3. Vào Cài đặt của app, dán vào ô "Gemini API key".',
  'Gói miễn phí có giới hạn số lượt mỗi ngày. Hết lượt app tự chuyển sang Claude (nếu có key) hoặc AI chạy trên máy.',
];

const _offline = [
  'Khi mất mạng app tự chuyển sang mô hình trên máy và tự quay lại trực tuyến khi có mạng.',
  '• Nhận diện giọng nói luôn chạy trên máy, không cần mạng sau khi đã tải mô hình lần đầu.',
  '• Dịch offline cần bộ dịch envit5; tóm tắt offline cần AI trên máy. Xem Cài đặt, mục "AI chạy trên máy (offline)". Chép mô hình vào thư mục models rồi bấm "Quét lại mô hình".',
  '• Bật "Chế độ offline" nếu muốn không gửi chữ ra ngoài dù đang có mạng. Độ chính xác sẽ thấp hơn.',
];

const _hardware = [
  'Cài đặt có thẻ "Cấu hình máy này" cho biết RAM, CPU, card đồ họa, ổ đĩa của máy bạn.',
  '• Bên dưới là đề xuất mô hình nhận diện phù hợp. Bấm "Áp dụng đề xuất" để chọn.',
  '• Máy yếu nên chọn mô hình nhẹ để chữ hiện nhanh; máy mạnh chọn mô hình lớn để chính xác hơn. Mô hình mới được tải ở lần ghi âm kế tiếp.',
];

const _update = [
  'Cài đặt có thẻ "Cập nhật ứng dụng".',
  '• App tự kiểm tra khi mở và báo nếu có bản mới. Bạn cũng bấm "Kiểm tra cập nhật" bất cứ lúc nào.',
  '• Windows: bấm "Tải và cài đặt", app tự đóng để cài bản mới rồi bạn mở lại. Bản ghi của bạn không bị mất.',
  '• Android: nút mở trang tải file mới, mở file đó để cài.',
];

const _noText = [
  '• Xem thanh Loa/Mic có nhảy không. Không nhảy nghĩa là chưa thu được âm thanh.',
  '• Chế độ Học chỉ thu âm thanh phát ra từ máy: hãy chắc video đang phát và loa không bị tắt tiếng. Chế độ Gặp mặt chỉ thu micro.',
  '• Cài đặt > "Thiết bị âm thanh": chọn đúng loa và micro, dùng nút "Kiểm tra micro" để biết micro nào nghe được bạn.',
  '• Trên điện thoại: vào cài đặt Android, cấp quyền micro cho app.',
  '• Nếu chữ ra nhưng toàn câu vô nghĩa: tăng "Độ nhạy tiếng nói" ở Cài đặt (kéo sang phải khi có nhiễu nền, sang trái khi bị bỏ sót tiếng nhỏ).',
];

const _wrongTerms = [
  '• Sai tên thiết bị, tên riêng: thêm vào từ điển của thư mục (xem mục "Từ điển riêng cho từng thư mục").',
  '• Giọng khó nghe (giọng Ấn, nói nhanh): chọn mô hình nhận diện lớn hơn ở Cài đặt, ví dụ "Chính xác nhất".',
  '• Muốn bản dịch tự nhiên hơn: nhập Gemini key và bật "Tự động tinh chỉnh bản dịch bằng Gemini". Câu đã sửa có biểu tượng ✨.',
];

const _slow = [
  '• Mở Cài đặt, xem thẻ "Cấu hình máy này". RAM trống thấp thì đóng bớt Chrome và ứng dụng khác.',
  '• Chọn mô hình nhận diện nhẹ hơn (Nhanh hoặc Cân bằng).',
  '• Dùng chế độ phù hợp: chế độ Học nhẹ hơn Họp online vì chỉ nhận diện một luồng âm thanh.',
];

const _support = [
  'Vào Cài đặt, bấm "Sao chép thông tin máy" rồi dán vào tin nhắn gửi cho người hỗ trợ. Thông tin gồm phiên bản app, Windows, RAM, CPU, mô hình đang dùng và tình trạng mạng; không có API key hay nội dung bản ghi.',
];
