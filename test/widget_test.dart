// IRCzone's own placeholder, so `flutter create` doesn't add its sample
// counter-app test (which expects a `MyApp` class that IRCzone doesn't have).
import 'package:flutter_test/flutter_test.dart';
import 'package:irczone/models.dart';

void main() {
  test('the built-in network is IRCzone over TLS', () {
    expect(irczoneNetwork.host, 'irc.irczone.org');
    expect(irczoneNetwork.port, 6697);
    expect(irczoneNetwork.tls, isTrue);
    expect(irczoneNetwork.locked, isTrue);
  });
}