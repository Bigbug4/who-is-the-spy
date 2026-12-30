import 'package:flutter_test/flutter_test.dart';
import 'package:uncover_agent/services/issue_report_service.dart';

void main() {
  test('未注入 SUPPORT_EMAIL 时反馈入口安全返回 false（不硬编码个人邮箱）', () async {
    expect(IssueReportService.supportEmail, isEmpty);
    expect(IssueReportService.isConfigured, isFalse);
    expect(
      await IssueReportService.sendLogsByEmail(issueType: '其他'),
      isFalse,
    );
  });
}
