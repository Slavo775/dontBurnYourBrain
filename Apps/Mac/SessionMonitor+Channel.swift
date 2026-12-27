import DontBurnCore

extension SessionMonitor {
    /// Keeps the channel open while a hook that `setup` knows of can send to
    /// it, or `commands` from outside are on, and closed otherwise: now, with
    /// each turn of that switch, and after each look at the profiles, as
    /// after an install or an uninstall. All three live as long as the app.
    ///
    /// The sample sessions follow neither: the launch arguments decide.
    func listen(whileNeededBy setup: HookSetup, or commands: OutsideCommands) {
        guard !isSample else { return }
        let follow = { [weak self, weak setup, weak commands] in
            guard let setup, let commands else { return }
            self?.listen(commands.isOn || setup.mayHaveHook)
        }
        setup.onLook = follow
        commands.onSwitch = follow
        follow()
    }
}
