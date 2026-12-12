// Compile with the exported client's build-dx11.hxml and this class as main.
// Optional arguments: two recordings of [LE time, player, size, raw saved state].
import bh.platform.net.Desync as D;
import flash.utils.ByteArray;
import sys.io.File;

@:access(bh.platform.net.Desync)
class HashCheck {
    static var player:Dynamic = {mSpawnBot:{}, mPlayerInput:{}};
    static function check(ok:Bool, msg:String) {
        if (!ok) throw msg;
    }

    static function sample(id:Int, history:Int, power:Int, swap:Bool):ByteArray {
        var b = new ByteArray();
        for (i in 0...947) b.writeByte(0);
        b.position = 276;
        b.writeInt(id);
        b.position = 659;
        b.writeInt(1);
        b.writeInt((history << 16) | power);
        b.position = 947; // 571 + 92 + 4 + 28 + 64 + 188
        b.writeInt(2);
        for (v in (swap ? [3,4,1,2] : [1,2,3,4])) b.writeInt(v);
        for (v in [-1,0,0]) b.writeInt(v);
        for (i in 0...82) b.writeByte(0);
        return b;
    }

    static function hash(b:ByteArray):UInt {
        var pos = b.position;
        var result = D.playerHash(player,b,[0]);
        check(b.position == pos, "cursor changed");
        return result;
    }

    static function recording(path:String) {
        var f = File.read(path);
        var records = new Map<Int,UInt>();
        var ids:Array<Dynamic> = [0];
        while (true) {
            var time:Int;
            try time = f.readInt32() catch (_:haxe.io.Eof) break;
            var i = f.readInt32();
            if (i == 0) ids = [0];
            var size = f.readInt32();
            var b = new ByteArray();
            for (k in 0...size) b.writeByte(f.readByte());
            records.set(time*10+i,D.playerHash(player,b,ids));
        }
        f.close();
        return records;
    }

    static function main() {
        var expected = hash(sample(1076,1076,10,false));
        check(expected == hash(sample(19,19,10,true)), "local IDs or map order");
        check(expected != hash(sample(19,20,10,false)), "broken link");
        check(expected != hash(sample(19,19,11,false)), "power");
        check(expected != hash(sample(0,0,10,false)), "absent hit");
        for (offset in [8,112,152,300,340,344,348,951,962]) {
            var b = sample(19,19,10,false);
            b.position = offset;
            b.writeByte(1);
            check(hash(b) != expected, "missed field "+offset);
        }
        check(D.unknownLayout == 0, "layout");
        var invalid = sample(19,19,10,false);
        invalid.position = 947;
        invalid.writeInt(0x7fffffff);
        hash(invalid);
        check(D.unknownLayout == 1, "bad length");
        D.reset();
        Sys.println("PASS checkpoint controls");
        var args = Sys.args();
        if (args.length == 2) {
            var a = recording(args[0]), b = recording(args[1]);
            var checks = 0, different = 0, scheduled = 0;
            for (k in a.keys()) {
                check(b.exists(k), "missing state");
                checks++;
                var t = Std.int(k/10);
                if (t % 320 == 16) scheduled++;
                if (a[k] != b[k]) {
                    if (different++ < 10) Sys.println("diff "+t+" player "+(k%10));
                    check(t % 320 != 16, "scheduled check failed");
                }
            }
            for (k in b.keys()) check(a.exists(k), "extra state");
            Sys.println('states=$checks different=$different scheduled=$scheduled unknown='+D.unknownLayout);
            check(scheduled > 0 && D.unknownLayout == 0, "recordings");
        }
    }
}
