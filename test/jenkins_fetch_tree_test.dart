import 'package:deployment/features/jenkins/data/jenkins_api.dart';
import 'package:deployment/features/jenkins/domain/jenkins_node.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('fetchTree 请求并解析最新构建号与上次完成构建的结果', () async {
    String? tree;
    final dio = Dio(
      BaseOptions(
        baseUrl: 'http://jenkins.example',
        validateStatus: (s) => s != null && s < 500,
      ),
    );
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          tree = options.queryParameters['tree'] as String?;
          handler.resolve(
            Response<dynamic>(
              requestOptions: options,
              statusCode: 200,
              data: <String, dynamic>{
                'jobs': [
                  {
                    '_class': 'org.jenkinsci.plugins.workflow.job.WorkflowJob',
                    'name': '(dev) antalpha-ai-gateway',
                    'url': 'http://jenkins.example/job/x/',
                    'color': 'blue_anime',
                    'buildable': true,
                    'lastBuild': {'number': 357},
                    'lastCompletedBuild': {'result': 'SUCCESS'},
                  },
                  {
                    '_class': 'com.cloudbees.hudson.plugins.folder.Folder',
                    'name': 'backend',
                    'url': 'http://jenkins.example/job/backend/',
                    'jobs': [
                      {
                        '_class': 'hudson.model.FreeStyleProject',
                        'name': 'never-built',
                        'url':
                            'http://jenkins.example/job/backend/job/never-built/',
                        'color': 'notbuilt',
                        'buildable': true,
                        'lastBuild': null,
                        'lastCompletedBuild': null,
                      },
                    ],
                  },
                ],
              },
            ),
          );
        },
      ),
    );

    final roots = await JenkinsApi(dio).fetchTree(depth: 1);

    expect(tree, contains('lastBuild[number]'));
    expect(tree, contains('lastCompletedBuild[result]'));
    // 子层级也要带上，目录下的项目才拿得到。
    expect(
      RegExp(r'lastBuild\[number\]').allMatches(tree!).length,
      greaterThanOrEqualTo(2),
    );

    final gateway = roots.firstWhere((n) => n.kind == JenkinsNodeKind.job);
    expect(gateway.lastBuildNumber, 357);
    expect(gateway.lastBuildResult, 'SUCCESS');

    final folder = roots.firstWhere((n) => n.kind == JenkinsNodeKind.folder);
    final neverBuilt = folder.children.single;
    expect(neverBuilt.fullName, 'backend/never-built');
    expect(neverBuilt.lastBuildNumber, isNull);
    expect(neverBuilt.lastBuildResult, isNull);
  });
}
