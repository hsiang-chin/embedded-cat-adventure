class GameState {
  int catHp = 5;
  int ratsAlive = 5;
  bool isPotionActive = false;
  bool isGameOver = false;
  bool isStageClear = false;
  String? pendingNotification;

  void onRatDefeated() {
    ratsAlive--;
  }

  void onCatHit() {
    catHp--;
    if (catHp <= 0) isGameOver = true;
  }

  void onPotionCollected() {
    isPotionActive = true;
    pendingNotification = 'Power Up!';
  }

  void onHealPotionCollected() {
    catHp = (catHp + 1).clamp(0, 5);
    pendingNotification = 'Heal +1!';
  }

  void reset() {
    catHp = 5;
    ratsAlive = 5;
    isPotionActive = false;
    isGameOver = false;
    isStageClear = false;
    pendingNotification = null;
  }
}
