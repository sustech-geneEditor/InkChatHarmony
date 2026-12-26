import { vibrator } from '@kit.SensorServiceKit';

export function pulse(enabled: boolean, milliseconds: number = 12): void {
  if (enabled && canIUse('SystemCapability.Sensors.MiscDevice')) {
    try {
      vibrator.startVibration({ type: 'time', duration: milliseconds }, { usage: 'touch' }).catch(() => {});
    } catch {
      // Optional feedback must never interfere with a tap.
    }
  }
}
