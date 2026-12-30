import 'package:uncover_agent/utils/app_logger.dart';
import 'package:url_launcher/url_launcher.dart';

class IssueReportService {
  /// 反馈邮箱由构建参数注入（--dart-define=SUPPORT_EMAIL=...）。
  /// 公开仓库不写死个人邮箱；未注入时反馈入口会提示未配置。
  static const String supportEmail = String.fromEnvironment(
    'SUPPORT_EMAIL',
    defaultValue: '',
  );

  static bool get isConfigured => supportEmail.trim().isNotEmpty;

  static Future<bool> sendLogsByEmail({
    String? userDescription,
    String? issueType,
  }) async {
    if (!isConfigured) {
      AppLogger.warning('Support email is not configured', name: 'IssueReportService');
      return false;
    }
    final normalizedIssueType = (issueType ?? '').trim().isEmpty ? '其他' : issueType!.trim();
    final body = AppLogger.buildIssueReport(
      userDescription: userDescription,
      issueType: normalizedIssueType,
    );
    final subject =
        'UncoverAgent 问题反馈[$normalizedIssueType] ${DateTime.now().toIso8601String()}';

    final uri = Uri(
      scheme: 'mailto',
      path: supportEmail,
      queryParameters: {
        'subject': subject,
        'body': body,
      },
    );

    final canLaunch = await canLaunchUrl(uri);
    if (!canLaunch) {
      AppLogger.warning('No email client available for issue report', name: 'IssueReportService');
      return false;
    }

    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (launched) {
      AppLogger.info('Issue report email client launched', name: 'IssueReportService');
    } else {
      AppLogger.warning('Failed to launch email client for issue report', name: 'IssueReportService');
    }

    return launched;
  }
}