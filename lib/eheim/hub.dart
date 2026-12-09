import 'package:aquarium_core/eheim/hub.dart';
import 'package:flutter/foundation.dart';

import 'flow_history.dart';
import 'local_network.dart';

export 'package:aquarium_core/eheim/hub.dart';

/// The app's connection to one EHEIM digital network: the shared
/// [EheimHubBase] as a [ChangeNotifier] for the screens, asking for the
/// Android local network permission before it connects.
class EheimHub extends EheimHubBase with ChangeNotifier {
  EheimHub(
    super.host, {
    super.connector,
    super.pollInterval,
    LocalNetworkAccess? localNetworkAccess,
    super.clock,
  }) : super(
         localNetworkAccess: localNetworkAccess ?? requestLocalNetworkAccess,
         deniedMessage: localNetworkDeniedMessage,
       );

  /// The hourly flow record of the filters, if kept.
  FlowHistory? flowHistory;

  @override
  void changed() => notifyListeners();

  @override
  String connectFailedHint() => host.endsWith('.local')
      ? ' Your phone or Wi-Fi extender may not pass on .local names: '
            'tap Search network or enter the IP address of the device.'
      : '';

  @override
  void dispose() {
    shutdown();
    super.dispose();
  }
}
