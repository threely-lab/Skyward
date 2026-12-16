import 'package:skyward/common/common.dart';
import 'package:skyward/enum/enum.dart';
import 'package:skyward/l10n/l10n.dart';
import 'package:skyward/models/models.dart';
import 'package:skyward/providers/config.dart';
import 'package:skyward/state.dart';
import 'package:skyward/views/config/dns.dart';
import 'package:skyward/views/config/general.dart';
import 'package:skyward/views/config/network.dart';
import 'package:skyward/views/config/ntp.dart';
import 'package:skyward/views/config/override.dart';
import 'package:skyward/views/config/settings_index.dart';
import 'package:skyward/views/config/tun.dart';
import 'package:skyward/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Rust configuration editors', () {
    setUp(() async {
      await AppLocalizations.load(const Locale('en'));
    });

    testWidgets(
      'saved ignored DNS entries stay hidden and IP input is validated',
      (tester) async {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        globalState.container = container;
        container
            .read(patchClashConfigProvider.notifier)
            .update(
              (state) => state.copyWith(
                dns: const Dns(nameserver: ['1.1.1.1']),
                dnsOverrideKeys: DnsOverrideKey.values.toSet(),
              ),
            );
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const TestApp(child: DnsView()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(OverrideEntry<DnsOverrideKey, Dns>), findsOneWidget);
        expect(find.byType(CommonSwitch), findsNothing);
        expect(
          find.text(currentAppLocalizations.rustDnsSettingsDesc),
          findsOneWidget,
        );
        final entry = tester.widget<ConfigListEditItem>(
          find.byType(ConfigListEditItem),
        );
        expect(
          entry.itemValidator!('1.1.1.1:5353', currentAppLocalizations),
          isNull,
        );
        expect(
          entry.itemValidator!(
            'https://dns.google/dns-query',
            currentAppLocalizations,
          ),
          currentAppLocalizations.rustDnsServerHint,
        );
      },
    );

    testWidgets('inbound authentication controls are hidden', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      globalState.container = container;
      container
          .read(networkSettingProvider.notifier)
          .update(
            (state) => state.copyWith(
              authentication: const AuthenticationProps(
                enable: true,
                username: 'user',
                password: 'pass',
              ),
            ),
          );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const TestApp(child: GeneralView()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(currentAppLocalizations.authentication), findsNothing);
      expect(find.text(currentAppLocalizations.account), findsNothing);
      expect(find.text(currentAppLocalizations.password), findsNothing);
      expect(find.byType(UaItem), findsOneWidget);
      expect(find.text('Hosts'), findsNothing);
      final titles = settingsEntries.map(
        (entry) => entry.title(currentAppLocalizations),
      );
      expect(titles, contains(currentAppLocalizations.userAgent));
      expect(titles, isNot(contains('Hosts')));
    });

    test(
      'quick edit rejects encrypted DNS and omits saved unsupported keys',
      () {
        final spec =
            DnsView.custom(1).spec as OverrideQuickEdit<DnsOverrideKey, Dns>;
        const dns = Dns(nameserver: ['1.1.1.1']);
        expect(
          DnsView.custom(1).spec.defaults.nameserver,
          defaultRustNameservers,
        );
        expect(
          spec.overrideYaml(dns, {
            DnsOverrideKey.nameserver,
            DnsOverrideKey.enable,
          }),
          isNot(contains('enable')),
        );
        expect(
          () => spec.validateOverride(
            spec.applyOverrideYaml(
              dns,
              'nameserver: [https://dns.google/dns-query]',
            ),
          ),
          throwsA(isA<MessageException>()),
        );
        final next = spec.applyOverrideYaml(dns, 'nameserver: ["[::1]:5353"]');
        spec.validateOverride(next);
        expect(next.model.nameserver, ['[::1]:5353']);
      },
    );

    test('TUN and NTP editors cannot offer unused tuning controls', () {
      expect(TunView(1).spec.values, [TunOverrideKey.mtu]);
      expect(NtpView(1).spec.values, isEmpty);
      expect(
        tunItems(isMipsStack: true).whereType<ConfigOptionsItem<String>>(),
        isEmpty,
      );
    });
  }, skip: !isRustCore());
}
