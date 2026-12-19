# Supervised device test

This separate Xcode UI test can send a real carrier message. It is excluded from the app target and normal regression suites. Use only for an explicitly authorized one-off self-test, with the owner present, on an unlocked paired iPhone. Verify the recipient and map in the draft before running. There is no automatic retry. Do not add it to CI.

The Ruby project generator uses the xcodeproj gem. Copy the two source files to an isolated build directory and run the generator there. Build the DeviceCheck scheme with the existing development team. Run only the single test against the already-open synthetic draft from the Debug alert rehearsal. It requires the exact test body and a unique enabled Send control. The tap result and Messages callback are separate events. Neither confirms receipt. Real emergency contacts require an independently provisioned delivery service for unattended sending.
