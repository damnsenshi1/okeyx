/// OkeyX kedi/köpek pozları. 16 poza ayrı şeffaf webp.
/// Kullanıcının evcil hayvan fotoğrafları bu repoda yok; yüz, renk ve aksesuar
/// tarif edilen desene göre sabitlendi (tekne kedi, maskeli krem köpek).
const mascotPoses = <String>[
  'happy',
  'love',
  'play',
  'surprised',
  'wink',
  'sad',
  'eating',
  'sleep',
  'yawn',
  'celebrate',
  'curious',
  'attention',
  'clean',
  'angry',
  'content',
  'request',
];

String mascotPoseAsset(String kind, String pose) {
  final animal = kind == 'dog' ? 'dog' : 'cat';
  final key = mascotPoses.contains(pose) ? pose : 'happy';
  return 'assets/fun/mascots/${animal}_$key.webp';
}

String mascotPoseFallback(String kind) => kind == 'dog' ? 'assets/fun/dog_happy.webp' : 'assets/fun/cat_happy.webp';
