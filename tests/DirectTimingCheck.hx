// Compile against the exported client using build-dx11.hxml with this class as main.
import bh.platform.net.P2PSession as P;
import bh.platform.net.PrivateServer;
import bh.platform.net.NetTune;
import bh.platform.net.Smoothing;
import port.runtime.As3;

@:access(bh.platform.net.P2PSession)
@:access(bh.platform.net.Smoothing)
class DirectTimingCheck {
    static function check(ok:Bool, description:String) {
        if (!ok) throw description;
    }

    public static function main() {
        var peer:Dynamic = P.newPeer(2);
        peer.direct = "127.0.0.1";
        peer.rtt = 120;
        As3.setIndex(P.peers, 2, peer);
        P.rollback = true;
        PrivateServer.readP2PSettings();
        P.delay = PrivateServer.p2pDelay;
        for (ping in [60, 115, 120, 145, 210]) {
            NetTune.reset();
            for (i in 0...16) P.addSample(peer.samples, ping);
            P.tune(10000);
            check(P.delay == 16 && NetTune.smoothingMs == 50 && Math.abs(Smoothing.tau * 2.3 - 50) < 0.001, "room settings");
        }
        for (fps in [60, 100, 144, 240, 360, 1000, 1500, 2000]) {
            var core:Dynamic = {mServerTimeThisTick:1200, mServerTimeLastTick:1200};
            var prev = 0;
            P.clockTenths = 0;
            P.syncedMs = 0;
            for (frame in 1...(3 * fps + 1)) {
                var now = Std.int(1000.0 * frame / fps);
                core.mServerTimeLastTick = core.mServerTimeThisTick;
                core.mServerTimeThisTick += now - prev;
                prev = now;
                // Peer is 200 ms behind initially. Each packet spends 60 ms in transit.
                var arrival = now - now % 16;
                peer.theirNow = 1000 + arrival - 60;
                peer.theirNowAt = arrival;
                P.syncClock(core, 0, now);
                check(core.mServerTimeThisTick >= core.mServerTimeLastTick, "clock reversed");
            }
            var gap = core.mServerTimeThisTick - 4000;
            Sys.println("fps="+fps+" gap="+gap+" corrected="+P.syncedMs);
            check(gap == 16 && P.syncedMs == 184, "fps-dependent correction");
        }
        for (kind in ["late", "ahead", "unknown", "stale", "gone", "paused", "hitch"]) {
            peer.theirNow = kind == "late" ? 1200 : (kind == "ahead" ? 940 : 500);
            peer.theirNowAt = kind == "stale" ? 0 : 1000;
            peer.rtt = kind == "unknown" ? -1 : 120;
            peer.gone = kind == "gone";
            var core:Dynamic = {mServerTimeThisTick:1000, mServerTimeLastTick:kind == "paused" ? 1000 : (kind == "hitch" ? 800 : 984)};
            P.syncClock(core, 0, 1000);
            check(core.mServerTimeThisTick == 1000, kind);
        }
        Sys.println("PASS Direct timing and fixed 16/50");
    }
}

