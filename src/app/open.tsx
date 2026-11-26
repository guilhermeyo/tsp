import { useRouter } from 'expo-router';
import { useEffect } from 'react';

/**
 * Where a relay URL lands when the native side REFUSED it.
 *
 * A widget row links to `simplephonern://open?u=<target>`, and `Relay` in
 * `ios/SimplePhone/AppDelegate.swift` handles it natively, before React Native
 * starts. A URL it handles never reaches JavaScript. One it refuses -- a
 * target the widget could not have linked, see `RelayAllowance` -- is passed
 * on like any other URL, and Expo Router routes it here. This screen's entire
 * job is to undo that navigation, so the app simply opens.
 *
 * It deliberately does NOT open anything. The native side refused the target
 * on purpose, and opening it here would undo that.
 */
export default function RelayScreen() {
  const router = useRouter();

  useEffect(() => {
    // `back()`, never `replace('/')` while there is somewhere to go back to.
    // A relay can arrive while the Appearance or the form sheet is open, and
    // popping only this screen leaves that sheet standing -- which is what
    // URLRelay did, since it dismissed nothing and did not care what was on
    // top. `presentation: 'transparentModal'` plus `animation: 'none'` in the
    // root layout is what makes the round trip invisible.
    //
    // `replace('/')` is the cold-launch floor: if the anchor ever fails to seed
    // `index` beneath us, this screen is the whole stack and there is no back.
    if (router.canGoBack()) {
      router.back();
    } else {
      router.replace('/');
    }
  }, [router]);

  return null;
}
