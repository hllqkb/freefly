/// Test and render modes (--self-test, --phone-remote-test, --render-*) run on
/// the user's own Mac while they work. In these modes no window, panel or
/// overlay is ever put on screen and the app never takes focus: views are
/// drawn off screen with cacheDisplay, which needs no visible window.
public enum Headless {
    public static var on = false
}
