import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:superhut/login/hut/sms_command.dart';
import 'package:superhut/login/unified_login_page.dart';
import 'package:superhut/utils/hut_user_api.dart';

import '../support/secure_storage_mock.dart';

Future<void> switchToPassword(WidgetTester tester) async {
  await tester.tap(find.text('密码登录'));
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(SecureStorageMock.install);
  tearDownAll(SecureStorageMock.uninstall);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SecureStorageMock.reset();
  });

  testWidgets('simplified layout keeps only the title and a clear mode switch', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: UnifiedLoginPage()),
    );
    await tester.pump();

    expect(find.text('工大盒子'), findsOneWidget);
    expect(
      find.text('登录后可按需同步课表；如果你只是想用慧生活798，也可以先不登录。'),
      findsNothing,
    );
    expect(find.text('支持智慧工大和教务系统账号登录'), findsNothing);
    expect(find.text('登录'), findsNothing);
    expect(find.byType(SvgPicture), findsNothing);

    // 默认验证码登录，且两种方式都明确标注
    expect(find.widgetWithText(FilledButton, '获取验证码'), findsOneWidget);
    expect(find.text('验证码登录'), findsOneWidget);
    expect(find.text('密码登录'), findsOneWidget);
  });

  testWidgets('guest continuation ignores duplicate taps while navigating', (
    tester,
  ) async {
    var homeRouteBuilds = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: UnifiedLoginPage(
          buildHomeRoute: ({int initialIndex = 0}) {
            homeRouteBuilds++;
            return MaterialPageRoute<void>(
              builder: (_) => Scaffold(body: Text('guest home $initialIndex')),
            );
          },
        ),
      ),
    );
    await tester.pump();

    final guestButton = find.widgetWithText(TextButton, '先逛功能');
    await tester.ensureVisible(guestButton);
    final button = tester.widget<TextButton>(guestButton);
    button.onPressed!();
    button.onPressed!();
    await tester.pumpAndSettle();

    expect(homeRouteBuilds, 1);
    expect(find.text('guest home 1'), findsOneWidget);
    expect(find.text('先逛功能'), findsNothing);
  });

  testWidgets('guest continuation recovers after route build throws', (
    tester,
  ) async {
    var homeRouteBuilds = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: UnifiedLoginPage(
          buildHomeRoute: ({int initialIndex = 0}) {
            homeRouteBuilds++;
            throw Exception('home route unavailable');
          },
        ),
      ),
    );
    await tester.pump();

    final guestButton = find.widgetWithText(TextButton, '先逛功能');
    await tester.ensureVisible(guestButton);
    final button = tester.widget<TextButton>(guestButton);
    button.onPressed!();
    await tester.pump();
    await tester.pump();

    expect(homeRouteBuilds, 1);
    expect(tester.takeException(), isNull);
    expect(find.text('无法进入游客模式，请稍后重试'), findsOneWidget);

    button.onPressed!();
    await tester.pump();
    await tester.pump();

    expect(homeRouteBuilds, 2);
  });

  testWidgets(
    'CAS login button ignores duplicate taps while login is pending',
    (tester) async {
      final loginCompleter = Completer<bool>();
      var loginCalls = 0;
      var credentialCalls = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: UnifiedLoginPage(
            buildHomeRoute: ({int initialIndex = 0}) {
              return MaterialPageRoute<void>(
                builder: (_) => Scaffold(body: Text('home $initialIndex')),
              );
            },
            loginWithHut: ({required username, required password}) {
              loginCalls++;
              expect(username, '20260001');
              expect(password, 'secret-pass');
              return loginCompleter.future;
            },
            loadJwxtCredentials: (_) async {
              credentialCalls++;
              return {'token': 'jwxt-token', 'my_client_ticket': 'jwxt-cookie'};
            },
          ),
        ),
      );
      await tester.pump();

      await switchToPassword(tester);

      await tester.enterText(find.byType(TextField).first, '20260001');
      await tester.enterText(find.byType(TextField).last, 'secret-pass');
      await tester.pump();

      final loginButton = find.widgetWithText(FilledButton, '登录并继续');
      final onPressed = tester.widget<FilledButton>(loginButton).onPressed;
      onPressed?.call();
      onPressed?.call();
      await tester.pump();

      expect(loginCalls, 1);
      expect(credentialCalls, 0);

      loginCompleter.complete(true);
      await tester.pumpAndSettle();

      expect(loginCalls, 1);
      expect(credentialCalls, 1);
      expect(find.text('home 0'), findsOneWidget);
    },
  );

  testWidgets('CAS login recovers after official login opener throws', (
    tester,
  ) async {
    var loginCalls = 0;
    var officialLoginCalls = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: UnifiedLoginPage(
          loginWithHut: ({required username, required password}) async {
            loginCalls++;
            return false;
          },
          openOfficialLogin: (
            context, {
            required username,
            required password,
          }) async {
            officialLoginCalls++;
            throw Exception('official login unavailable');
          },
        ),
      ),
    );
    await tester.pump();

    await switchToPassword(tester);

    await tester.enterText(find.byType(TextField).first, '20260001');
    await tester.enterText(find.byType(TextField).last, 'secret-pass');
    await tester.pump();

    final loginButton = find.widgetWithText(FilledButton, '登录并继续');
    var onPressed = tester.widget<FilledButton>(loginButton).onPressed;
    onPressed?.call();
    await tester.pump();
    await tester.pump();

    expect(loginCalls, 1);
    expect(officialLoginCalls, 1);
    expect(tester.takeException(), isNull);
    expect(find.text('无法打开教务系统官方登录页面，请稍后重试'), findsOneWidget);

    onPressed = tester.widget<FilledButton>(loginButton).onPressed;
    onPressed?.call();
    await tester.pump();
    await tester.pump();

    expect(loginCalls, 2);
    expect(officialLoginCalls, 2);
  });

  testWidgets('saved credentials do not override user edits', (tester) async {
    final savedCredentials = Completer<({String username, String password})>();

    await tester.pumpWidget(
      MaterialApp(
        home: UnifiedLoginPage(
          loadSavedLoginCredentials: () => savedCredentials.future,
        ),
      ),
    );
    await tester.pump();

    await switchToPassword(tester);

    await tester.enterText(find.byType(TextField).first, 'typed-user');
    await tester.enterText(find.byType(TextField).last, 'typed-pass');
    await tester.pump();

    savedCredentials.complete((username: 'saved-user', password: 'saved-pass'));
    await tester.pump();

    final usernameField = tester.widget<TextField>(
      find.byType(TextField).first,
    );
    final passwordField = tester.widget<TextField>(find.byType(TextField).last);
    expect(usernameField.controller?.text, 'typed-user');
    expect(passwordField.controller?.text, 'typed-pass');
  });

  testWidgets('saved credential load failure does not interrupt typing', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: UnifiedLoginPage(
          loadSavedLoginCredentials: () async {
            throw Exception('secure storage unavailable');
          },
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('读取已保存账号失败，请手动输入'), findsOneWidget);

    await switchToPassword(tester);

    await tester.enterText(find.byType(TextField).first, 'typed-user');
    await tester.enterText(find.byType(TextField).last, 'typed-pass');
    await tester.pump();

    final usernameField = tester.widget<TextField>(
      find.byType(TextField).first,
    );
    final passwordField = tester.widget<TextField>(find.byType(TextField).last);
    expect(usernameField.controller?.text, 'typed-user');
    expect(passwordField.controller?.text, 'typed-pass');
  });

  testWidgets('returnToCaller pops with true instead of replacing home', (
    tester,
  ) async {
    bool? popResult;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return ElevatedButton(
              onPressed: () async {
                popResult = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder:
                        (_) => UnifiedLoginPage(
                          returnToCaller: true,
                          loginWithHut: ({
                            required username,
                            required password,
                          }) async {
                            return true;
                          },
                          loadJwxtCredentials: (_) async {
                            return {'token': 't', 'my_client_ticket': 'c'};
                          },
                        ),
                  ),
                );
              },
              child: const Text('open login'),
            );
          },
        ),
      ),
    );

    await tester.tap(find.text('open login'));
    await tester.pumpAndSettle();

    await switchToPassword(tester);

    await tester.enterText(find.byType(TextField).first, '20260001');
    await tester.enterText(find.byType(TextField).last, 'secret-pass');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '登录并继续'));
    await tester.pumpAndSettle();

    expect(popResult, isTrue);
    expect(find.text('open login'), findsOneWidget);
  });

  testWidgets('returnToCaller hides guest continuation buttons', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: UnifiedLoginPage(returnToCaller: true)),
    );
    await tester.pump();

    expect(find.text('先逛功能'), findsNothing);
    expect(find.text('暂不登录'), findsNothing);
  });

  testWidgets('password login needMfa switches to SMS with inline warning', (
    tester,
  ) async {
    var loginCalls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: UnifiedLoginPage(
          loginWithHutDetailed: ({required username, required password}) async {
            loginCalls++;
            return const HutAuthResult(
              success: true,
              needMfa: true,
              message: '需要二次验证',
            );
          },
          smsCommand: HutSmsLoginCommand(),
        ),
      ),
    );
    await tester.pump();
    await switchToPassword(tester);

    await tester.enterText(find.byType(TextField).first, '20260001');
    await tester.enterText(find.byType(TextField).last, 'secret-pass');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '登录并继续'));
    await tester.pump();
    await tester.pump();

    expect(loginCalls, 1);
    expect(find.text('需要二次验证'), findsOneWidget);
    // 自动切回验证码模式：手机号框可见
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('mode switch link toggles between sms and password', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: UnifiedLoginPage(
          smsCommand: HutSmsLoginCommand(),
        ),
      ),
    );
    await tester.pump();

    // 默认验证码 → 切密码：分段按钮明确标出两种方式
    await switchToPassword(tester);
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.text('验证码登录'), findsOneWidget);
    expect(find.text('密码登录'), findsOneWidget);

    // 切回验证码
    await tester.tap(find.text('验证码登录'));
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('account typed in password mode carries over to sms mode', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: UnifiedLoginPage()));
    await tester.pump();
    await switchToPassword(tester);

    await tester.enterText(find.byType(TextField).first, '13800138000');
    await tester.pump();

    await tester.tap(find.text('验证码登录'));
    await tester.pump();

    final mobileField = tester.widget<TextField>(find.byType(TextField));
    expect(mobileField.controller?.text, '13800138000');
  });

  testWidgets('account typed in sms mode carries over to password mode', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: UnifiedLoginPage()));
    await tester.pump();

    await tester.enterText(find.byType(TextField), '20260001');
    await tester.pump();

    await switchToPassword(tester);

    final usernameField = tester.widget<TextField>(
      find.byType(TextField).first,
    );
    expect(usernameField.controller?.text, '20260001');
  });

  testWidgets('manually typed account in target mode is not overwritten', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: UnifiedLoginPage()));
    await tester.pump();

    // 验证码模式先输一个号
    await tester.enterText(find.byType(TextField), '13800138000');
    await tester.pump();

    await switchToPassword(tester);
    await tester.enterText(find.byType(TextField).first, '20260001');
    await tester.pump();

    await tester.tap(find.text('验证码登录'));
    await tester.pump();

    // 密码模式里已手动输入的账号不被覆盖
    final mobileField = tester.widget<TextField>(find.byType(TextField));
    expect(mobileField.controller?.text, '13800138000');
  });

  testWidgets('clear button appears with content and clears the field', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: UnifiedLoginPage()));
    await tester.pump();
    await switchToPassword(tester);

    final usernameField = find.byType(TextField).first;

    // 空内容：没有叉号
    expect(find.byIcon(Icons.close_rounded), findsNothing);

    await tester.enterText(usernameField, '20260001');
    await tester.pump();

    expect(find.byIcon(Icons.close_rounded), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pump();

    final field = tester.widget<TextField>(usernameField);
    expect(field.controller?.text, isEmpty);
    expect(find.byIcon(Icons.close_rounded), findsNothing);
  });

  testWidgets('clear button hides again after clearing the content', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: UnifiedLoginPage()));
    await tester.pump();
    await switchToPassword(tester);

    final usernameField = find.byType(TextField).first;
    final passwordField = find.byType(TextField).last;

    await tester.enterText(usernameField, '20260001');
    await tester.enterText(passwordField, 'secret-pass');
    await tester.pump();

    expect(find.byIcon(Icons.close_rounded), findsNWidgets(2));

    // 只清学号，密码里的叉号仍在
    await tester.tap(find.byIcon(Icons.close_rounded).first);
    await tester.pump();

    expect(tester.widget<TextField>(usernameField).controller?.text, isEmpty);
    expect(tester.widget<TextField>(passwordField).controller?.text, 'secret-pass');
    expect(find.byIcon(Icons.close_rounded), findsOneWidget);
  });

  testWidgets('clear button color comes from the current theme', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: UnifiedLoginPage()));
    await tester.pump();
    await switchToPassword(tester);

    await tester.enterText(find.byType(TextField).first, '20260001');
    await tester.pump();

    final clearButton = tester.widget<IconButton>(
      find.ancestor(
        of: find.byIcon(Icons.close_rounded),
        matching: find.byType(IconButton),
      ),
    );
    final expected = Theme.of(
      tester.element(find.byType(UnifiedLoginPage)),
    ).colorScheme.onSurfaceVariant;
    expect(clearButton.color, expected);
  });
}
