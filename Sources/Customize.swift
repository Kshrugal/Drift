import AppKit
extension Controller {
    func setupSampling() {
        updateEdgeTimer()
        guard bar.isVisible, !folded, !hidden, m.visible(.stats), shields.subtracting(["presentation"]).isEmpty else {
            sampler?.invalidate()
            sampler = nil
            return
        }
        let interval = max(1,min(5,prefs.object(forKey:"refreshSeconds") as? Double ?? 2))
        guard sampler?.timeInterval != interval else { return }
        sampler?.invalidate()
        sampler = Timer.scheduledTimer(withTimeInterval:interval,repeats:true) { [weak self] _ in MainActor.assumeIsolated {
            guard let self, self.bar.isVisible, !self.folded else { return }
            self.m.sample(self.showingHardware)
        } }
        sampler?.tolerance = interval*0.15
    }
}
