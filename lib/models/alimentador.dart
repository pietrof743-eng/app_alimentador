/// Alimentador descoberto na rede local via UDP.
class Alimentador {
  const Alimentador({required this.ip, required this.porta});

  final String ip;
  final int porta;

  String get url => 'http://$ip:$porta';

  String get nome => 'Alimentador $ip';
}
