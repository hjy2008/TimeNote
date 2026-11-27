import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/services/update/update_service.dart';

/// 自动更新里的纯函数单测：版本比较、Release JSON 解析、镜像地址拼接。
/// （网络请求与原生安装通道不在这里测，见 sop.md 的真机验证步骤）
void main() {
  group('versionSegments', () {
    test('补齐成三段', () {
      expect(versionSegments('2.10'), [2, 10, 0]);
      expect(versionSegments('v2.10.1'), [2, 10, 1]);
      expect(versionSegments('2.10.1-rc1'), [2, 10, 1]);
    });
  });

  group('versionIsNewer', () {
    test('主版本/次版本/补丁比较', () {
      expect(versionIsNewer('2.10.0', '2.9.0'), isTrue);
      expect(versionIsNewer('2.9.0', '2.10.0'), isFalse);
      expect(versionIsNewer('2.9.10', '2.9.9'), isTrue);
      expect(versionIsNewer('3.0.0', '2.99.99'), isTrue);
    });

    test('相同版本不算更新', () {
      expect(versionIsNewer('2.10.0', '2.10.0'), isFalse);
      expect(versionIsNewer('v2.10.0', '2.10.0'), isFalse);
    });
  });

  group('parseLatestRelease', () {
    Map<String, dynamic> releaseJson({
      String tag = 'v2.10.0',
      List<Map<String, dynamic>>? assets,
    }) =>
        <String, dynamic>{
          'tag_name': tag,
          'name': '时笺 $tag',
          'body': '- 新增自动检查更新\n- 下载完成提示安装',
          'html_url':
              'https://github.com/hjy2008/TimeNote/releases/tag/$tag',
          'published_at': '2026-12-01T10:00:00Z',
          'assets': assets ??
              [
                {
                  'name': 'tasks-shijian-2.10.0.apk',
                  'size': 63367416,
                  'browser_download_url':
                      'https://github.com/hjy2008/TimeNote/releases/download/v2.10.0/tasks-shijian-2.10.0.apk',
                },
              ],
        };

    test('取版本号、说明、体积和镜像下载地址', () {
      final r = parseLatestRelease(releaseJson());
      expect(r, isNotNull);
      expect(r!.version, '2.10.0');
      expect(r.tagName, 'v2.10.0');
      expect(r.notes, contains('自动检查更新'));
      expect(r.apkSize, 63367416);
      expect(r.sizeText, '60.4 MB');
      expect(r.apkFileName, 'tasks-shijian-2.10.0.apk');
      expect(r.directApkUrl.toString(),
          'https://github.com/hjy2008/TimeNote/releases/download/v2.10.0/tasks-shijian-2.10.0.apk');
      // 下载地址统一走 gh-proxy 镜像前缀
      expect(r.apkUrl.toString(),
          'https://gh-proxy.org/https://github.com/hjy2008/TimeNote/releases/download/v2.10.0/tasks-shijian-2.10.0.apk');
      expect(r.pageUrl.toString(),
          'https://github.com/hjy2008/TimeNote/releases/tag/v2.10.0');
    });

    test('多个 apk 资产时优先选文件名带版本号的那个', () {
      final r = parseLatestRelease(releaseJson(assets: [
        {
          'name': 'tasks-shijian-2.9.0.apk',
          'size': 63367416,
          'browser_download_url':
              'https://github.com/hjy2008/TimeNote/releases/download/v2.10.0/tasks-shijian-2.9.0.apk',
        },
        {
          'name': 'tasks-shijian-2.10.0.apk',
          'size': 64000000,
          'browser_download_url':
              'https://github.com/hjy2008/TimeNote/releases/download/v2.10.0/tasks-shijian-2.10.0.apk',
        },
      ]));
      expect(r!.apkSize, 64000000);
      expect(r.apkFileName, 'tasks-shijian-2.10.0.apk');
    });

    test('没有 apk 资产时按约定文件名拼出直链', () {
      final r = parseLatestRelease(releaseJson(assets: []));
      expect(r!.directApkUrl.toString(),
          'https://github.com/hjy2008/TimeNote/releases/download/v2.10.0/tasks-shijian-2.10.0.apk');
      expect(r.apkSize, 0);
      expect(r.sizeText, '未知大小');
    });

    test('资产文件名里的中文等字符会被清洗成可落盘的文件名', () {
      final r = parseLatestRelease(releaseJson(assets: [
        {
          'name': 'tasks-时笺-2.10.0.apk',
          'size': 1,
          'browser_download_url':
              'https://github.com/hjy2008/TimeNote/releases/download/v2.10.0/tasks-%E6%97%B6%E7%AC%BA-2.10.0.apk',
        },
      ]));
      expect(r!.apkFileName.endsWith('.apk'), isTrue);
      expect(r.apkFileName.contains('时'), isFalse);
      expect(r.directApkUrl.path, contains('%E6%97%B6'));
    });

    test('缺少 tag_name 时返回 null', () {
      expect(parseLatestRelease(<String, dynamic>{'assets': []}), isNull);
      expect(parseLatestRelease(<String, dynamic>{'tag_name': '  '}), isNull);
    });
  });
}
