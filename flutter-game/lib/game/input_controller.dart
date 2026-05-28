class InputState {
  double joystickX = 0; // -255 ~ 255, VRx axis
  double joystickY = 0; // -255 ~ 255, VRy axis (used for left/right movement)
  bool jump = false;
  bool crouch = false;
  double accelX = 0; // MPU-6050 x-axis (m/s²)
  bool attack = false; // from ESP32-CAM gesture

  void reset() {
    jump = false;
    attack = false;
  }
}
