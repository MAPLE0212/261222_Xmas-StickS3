/// アプリ全体で使う単調増加の時計 (マイクロ秒)。
/// StickS3 との時計合わせも、曲の時刻も、すべてこれを基準にする。
final Stopwatch _clock = Stopwatch()..start();

int nowUs() => _clock.elapsedMicroseconds;
double nowMs() => _clock.elapsedMicroseconds / 1000.0;
