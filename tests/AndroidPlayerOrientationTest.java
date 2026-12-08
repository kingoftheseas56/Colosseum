import org.colosseum.platform.PlayerOrientationRequest;

public final class AndroidPlayerOrientationTest {
    private static void expect(int actual, int expected) {
        if (actual != expected) throw new AssertionError(actual + " != " + expected);
    }
    public static void main(String[] args) {
        PlayerOrientationRequest policy = new PlayerOrientationRequest();
        expect(policy.update(false, -1), -1);
        expect(policy.update(true, -1), 6);
        expect(policy.update(true, 6), 6);
        // Source switching/resume must never save landscape as the old request.
        expect(policy.update(true, 1), 6);
        expect(policy.update(false, 6), -1);
        expect(policy.update(false, 1), 1);
        expect(policy.update(true, 1), 6);
        if (!policy.active()) throw new AssertionError("Missing orientation ownership");
        expect(policy.update(false, 6), 1);
        if (policy.active()) throw new AssertionError("Orientation ownership retained");
        expect(policy.update(true, 6), 6);
        expect(policy.update(false, 6), 6); // app sensorLandscape baseline
        expect(policy.update(true, 0), 6);
        expect(policy.update(false, 6), 0); // app fixed-landscape baseline
        expect(policy.updateBrowsingMode(true, 6), 1);
        expect(policy.update(true, 1), 6);
        expect(policy.update(false, 6), 1);
        expect(policy.updateBrowsingMode(false, 1), 6);
        expect(policy.update(true, 6), 6);
        expect(policy.updateBrowsingMode(true, 6), 6);
        expect(policy.update(false, 6), 1); // preference changed while playback owned orientation
        System.out.println("PASS: sensor landscape, repeated enter/resume, previous request, repeated exit");
    }
}
