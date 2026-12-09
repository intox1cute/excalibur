package bh.platform.net
{
   import flash.events.Event;
   import flash.filesystem.File;
   import flash.filesystem.FileMode;
   import flash.filesystem.FileStream;
   import flash.utils.ByteArray;
   import flash.utils.getTimer;
   import bh.platform.Hooks;
   import bh.platform.Platform;

   public final class SpectateFeed
   {
      public static const START:int = 10104;
      public static const INPUTS:int = 10106;
      public static const BEGIN:int = 10107;

      public static var last:String = "idle";

      public static var lead:int = 0;

      private static var rows:Array = null;
      private static var next:int = 0;
      private static var t0:int = 0;
      private static var endAt:uint = 0;
      private static var ended:Boolean = false;
      private static var batches:int = 0;
      private static var stage:Object = null;

      public function SpectateFeed()
      {
      }

      public static function play(name:String, holdPort:int = 0) : String
      {
         stop();
         var core:Object = Object(GameApp.mainInstance).game;
         if(holdPort > 0 && !(core.mSpectateServerConn != null && core.mSpectateServerConn.isConnected()))
         {
            core.mSpectateServerConn = new TcpConnection(null,null);
            core.mSpectateServerConn.Connect("127.0.0.1",holdPort);
         }
         var r:Object = readReplay(name);
         if(r.error != null)
         {
            return last = r.error;
         }
         var replay:ReplayData = r.replay;
         var heroes:uint = r.heroes;
         var start:NetPacket = r.start;
         rows = r.rows;
         endAt = replay.endtimeMS;
         next = 0;
         batches = 0;
         ended = false;
         if(!Net.deliver(start))
         {
            rows = null;
            return last = "no link updater";
         }
         var begin:NetPacket = new NetPacket(BEGIN);
         begin.SendBool(true);
         Net.deliver(readable(begin));
         t0 = getTimer();
         stage = GameApp.mainInstance.stage;
         stage.addEventListener(Event.ENTER_FRAME,onFrame);
         last = "playing " + r.file + ": seed " + replay.mRandomSeed + ", level " + replay.mLeveltype.mLevelID + ", " +
            replay.mEntIDList.length + " players, " + heroes + " legends each, " + rows.length + " inputs, end " + endAt +
            ", game mode now " + core.mGameState;
         return last;
      }

      private static function readReplay(name:String, startType:int = START) : Object
      {
         var file:File = GameUtil.method_3682().resolvePath(name);
         if(!file.exists)
         {
            return {"error":"no replay " + name};
         }
         var bytes:ByteArray = new ByteArray();
         var s:FileStream = new FileStream();
         s.open(file,FileMode.READ);
         s.readBytes(bytes);
         s.close();
         ScreenManager.subScreenReplays.method_845(bytes,file.name);
         var bits:BitStream = new BitStream(bytes);
         var replay:ReplayData = new ReplayData();
         var ok:Boolean = replay.ReadFromBitStream(file.name,bits);
         bits.DestroyBitStream();
         if(!ok)
         {
            return {"error":"replay not readable: " + file.name};
         }
         var heroes:uint = replay.mGameSettings.NumberOfHeroesPerPlayer();
         var start:NetPacket = startPacket(replay.mRandomSeed,replay.mLeveltype.mLevelID,0,replay.mGameSettings,heroes,
            replay.mEntIDList,replay.var_14924,replay.mCharacterName,replay.mPlayerDataList,startType);
         var out:Array = [];
         for each(var ent:uint in replay.mEntIDList)
         {
            var times:Vector.<uint> = Object(replay.var_4249).h[ent];
            var inputs:Vector.<uint> = Object(replay.var_6896).h[ent];
            if(times == null || inputs == null)
            {
               continue;
            }
            for(var i:int = 0; i < times.length; i++)
            {
               out.push([times[i],ent,inputs[i]]);
            }
         }
         out.sortOn([0,1],[Array.NUMERIC,Array.NUMERIC]);
         var lastOf:Object = {};
         for each(var row:Array in out)
         {
            lastOf[row[1]] = row[2];
         }
         for(var who:String in lastOf)
         {
            out.push([uint(replay.endtimeMS + 2500),uint(who),uint(lastOf[who])]);
         }
         return {"replay":replay,"heroes":heroes,"start":start,"rows":out,"file":file.name};
      }

      public static function record(name:String, out:String, batchMs:int = 50) : String
      {
         var r:Object = readReplay(name,UP_START);
         if(r.error != null)
         {
            return r.error;
         }
         var lines:Array = [JSON.stringify({"t":0,"type":START,"hex":hexOf(NetPacket(r.start).method_7220())})];
         var all:Array = r.rows;
         var batchCount:int = 0;
         var i:int = 0;
         while(i < all.length)
         {
            var until:uint = uint(all[i][0]) + uint(batchMs);
            var j:int = i;
            while(j < all.length && uint(all[j][0]) < until)
            {
               j++;
            }
            var p:NetPacket = inputsPacket(all.slice(i,j),UP_INPUTS);
            lines.push(JSON.stringify({"t":Number(all[j - 1][0]) / 1000,"type":INPUTS,"hex":hexOf(p.method_7220())}));
            batchCount++;
            i = j;
         }
         var file:File = Platform.dataFile(out);
         var fs:FileStream = new FileStream();
         fs.open(file,FileMode.WRITE);
         fs.writeUTFBytes(lines.join("\n") + "\n");
         fs.close();
         return "recorded " + r.file + " as " + file.nativePath + ": " + all.length + " rows in " + batchCount +
            " batches, end " + ReplayData(r.replay).endtimeMS;
      }

      private static function hexOf(b:ByteArray) : String
      {
         var out:String = "";
         for(var i:int = 0; i < b.length; i++)
         {
            var v:int = b[i];
            out += (v < 16 ? "0" : "") + v.toString(16);
         }
         return out;
      }

      public static function state() : String
      {
         if(rows == null)
         {
            return last;
         }
         return last + "; sent " + next + "/" + rows.length + " in " + batches + " batches, next at " +
            (next < rows.length ? rows[next][0] : "-") + ", feed time " + (getTimer() - t0 + lead);
      }

      public static function stop() : void
      {
         if(stage != null)
         {
            stage.removeEventListener(Event.ENTER_FRAME,onFrame);
            stage = null;
         }
         rows = null;
      }

      private static function onFrame(e:Event) : void
      {
         try
         {
            var now:uint = uint(getTimer() - t0 + lead);
            var upTo:int = next;
            while(upTo < rows.length && uint(rows[upTo][0]) <= now)
            {
               upTo++;
            }
            var core:Object = Object(GameApp.mainInstance).game;
            if(next == 0 && core.mSpectateServerConn != null && !core.mSpectateServerConn.isConnected())
            {
               last = last.split("; waiting")[0] + "; waiting for the spectate connection";
               t0 = getTimer();
               return;
            }
            if(upTo > next)
            {
               Net.deliver(inputsPacket(rows.slice(next,upTo)));
               next = upTo;
               batches++;
            }
            if(next >= rows.length && !ended)
            {
               ended = true;
               last = "all sent: " + rows.length + " inputs in " + batches + " batches, " + (getTimer() - t0) + " ms";
               stop();
            }
         }
         catch(err:Error)
         {
            last = "feed error: " + err.getStackTrace();
            stop();
         }
      }

      private static function readable(packet:NetPacket) : NetPacket
      {
         var body:ByteArray = new ByteArray();
         var written:ByteArray = packet.method_7220();
         body.writeBytes(written,0,written.length);
         body.position = 0;
         var type:int = int(packet.type);
         packet.DestroyPacket();
         return new NetPacket(type,body);
      }

      public static function startPacket(seed:uint, level:uint, teamMode:uint, settings:GameSettings, heroes:uint,
         entities:Object, playerIds:Object, names:Object, data:Object, type:int = START) : NetPacket
      {
         var p:NetPacket = new NetPacket(type);
         var extras:Boolean = false;
         for each(var e:uint in entities)
         {
            if(data[e] != null && PlayerData(data[e]).var_9643 != null)
            {
               extras = true;
            }
         }
         p.writeUint(seed);
         p.writeUint(level);
         p.writeUint(teamMode);
         p.writeUint(0);
         p.writeUint(0);
         p.writeUint(heroes);
         p.SendBool(extras);
         settings.method_4317(p);
         var count:uint = 0;
         for each(e in entities)
         {
            if(data[e] != null)
            {
               count++;
            }
         }
         p.writeUint(count);
         for each(e in entities)
         {
            var d:PlayerData = data[e];
            if(d == null)
            {
               continue;
            }
            p.writeUint(e);
            p.writeUint(uint(playerIds[e]));
            p.writeUint(d.var_9516);
            p.writeString(names[e] != null ? String(names[e]) : "");
            p.writeString(d.mClanName);
            p.writeUint(d.var_2876);
            p.writeUint(d.mRating);
            p.writeUint(d.var_3302);
            p.writeUint(d.mColorID);
            p.writeUint(d.mSpawnBotID);
            p.writeUint(d.var_13173);
            p.writeUint(d.var_9062);
            p.writeUint(d.mTrailEffectID);
            p.writeUint(d.mPlayerThemeID);
            for(var k:int = 0; k < 8; k++)
            {
               p.writeUint(d.mTaunt0[k]);
            }
            p.SendUnsignedShort(d.mWinTaunt);
            p.SendUnsignedShort(d.mLoseTaunt);
            var flags:Array = d.var_2204.var_3879;
            for(k = 0; k < flags.length; k += 2)
            {
               p.SendBool(true);
               p.writeUint(uint(flags[k]));
               p.writeUint(k + 1 < flags.length ? uint(flags[k + 1]) : 0);
            }
            p.SendBool(false);
            p.SendUnsignedShort(d.mAvatar);
            p.writeUint(d.var_6570);
            p.writeUint(d.mTeam);
            p.writeUint(d.var_6725);
            p.SendUnsignedShort(d.var_6171);
            for(k = 0; k < int(heroes); k++)
            {
               var h:HeroData = d.mHeroDataList[k];
               p.writeUint(h.var_12052 & 0xFFFF);
               p.writeUint(h.mCostumeID);
               p.writeUint(h.mRuneIndex);
               p.writeUint(h.mWeaponSkinValues);
               p.writeUint(h.mHeroLevel);
            }
            if(extras)
            {
               var x:class_189 = d.var_9643;
               p.SendBool(x != null);
               if(x != null)
               {
                  p.SendUnsignedShort(x.var_13605);
                  p.writeUint(x.var_11217);
                  p.writeUint(x.var_4446);
               }
            }
         }
         if(type == UP_START)
         {
            p.writeUint(ITEMS_MARK);
            p.writeUint(uint(Object(GameApp.mainInstance).game.var_14924));
         }
         return type == START ? readable(p) : p;
      }

      public static const ITEMS_MARK:uint = 0x4D4F4449;

      private static var mapped:int = 0;

      private static function remapStart(packet:NetPacket) : Boolean
      {
         try
         {
            var bits:Object = packet.payload;
            if(bits == null || uint(bits.mReadBitIndex) % 8 != 0)
            {
               return false;
            }
            var at:uint = uint(uint(bits.mReadBitIndex) / 8);
            var host:uint = copyStart(new NetPacket(START,bits.mByteList,at),new NetPacket(START),0);
            var me:uint = uint(Object(GameApp.mainInstance).game.var_14924);
            if(host == 0 || host == me || !ModItems.knows(host))
            {
               if(host != 0 && host != me)
               {
                  PrivateServer.log("spectate: no mod item list from the host " + host + "; its item ids are used as they are");
               }
               return false;
            }
            mapped = 0;
            var w:NetPacket = new NetPacket(START);
            copyStart(new NetPacket(START,bits.mByteList,at),w,host);
            var r:NetPacket = readable(w);
            PrivateServer.log("spectate: match set-up with the host " + host + "'s mod item ids turned into this PC's (" + mapped +
               " changed)");
            Object(GameApp.mainInstance).game.linkUpdater.ReadSpectateHeaders(r);
            r.DestroyPacket();
            return true;
         }
         catch(e:Error)
         {
            PrivateServer.log("spectate: match set-up ids not mapped (" + e.message + ")");
         }
         return false;
      }

      private static function itemOf(table:String, host:uint, v:uint) : uint
      {
         if(host == 0)
         {
            return v;
         }
         var out:uint = ModItems.id(table,host,v);
         if(out != v)
         {
            mapped++;
         }
         return out;
      }

      private static function copyStart(r:NetPacket, w:NetPacket, host:uint) : uint
      {
         var k:int;
         for(k = 0; k < 5; k++)
         {
            w.writeUint(r.readUint());
         }
         var heroes:uint = r.readUint();
         w.writeUint(heroes);
         var extras:Boolean = r.ReceiveBool();
         w.SendBool(extras);
         var settings:GameSettings = new GameSettings();
         settings.ReadFromPacket(r);
         settings.method_4317(w);
         var count:uint = r.readUint();
         w.writeUint(count);
         for(var n:uint = 0; n < count; n++)
         {
            w.writeUint(r.readUint());
            w.writeUint(r.readUint());
            w.writeUint(r.readUint());
            w.writeString(r.readString());
            w.writeString(r.readString());
            for(k = 0; k < 3; k++)
            {
               w.writeUint(r.readUint());
            }
            w.writeUint(itemOf("ColorSchemeTypes",host,r.readUint()));
            w.writeUint(itemOf("SpawnBotTypes",host,r.readUint()));
            w.writeUint(itemOf("CompanionTypes",host,r.readUint()));
            w.writeUint(r.readUint());
            w.writeUint(itemOf("TrailEffectTypes",host,r.readUint()));
            w.writeUint(itemOf("PlayerThemeTypes",host,r.readUint()));
            for(k = 0; k < 8; k++)
            {
               w.writeUint(itemOf("TauntTypes",host,r.readUint()));
            }
            w.SendUnsignedShort(itemOf("TauntTypes",host,r.ReceiveUnsignedShort()));
            w.SendUnsignedShort(itemOf("TauntTypes",host,r.ReceiveUnsignedShort()));
            while(r.ReceiveBool())
            {
               w.SendBool(true);
               w.writeUint(r.readUint());
               w.writeUint(r.readUint());
            }
            w.SendBool(false);
            w.SendUnsignedShort(itemOf("avatarTypes",host,r.ReceiveUnsignedShort()));
            for(k = 0; k < 3; k++)
            {
               w.writeUint(r.readUint());
            }
            w.SendUnsignedShort(itemOf("MonikerTypes",host,r.ReceiveUnsignedShort()));
            for(k = 0; k < int(heroes); k++)
            {
               w.writeUint(r.readUint());
               w.writeUint(itemOf("costumeTypes",host,r.readUint()));
               w.writeUint(r.readUint());
               var weapons:uint = r.readUint();
               var both:uint = host != 0 ? ModItems.weapons(host,weapons) : weapons;
               if(both != weapons)
               {
                  mapped++;
               }
               w.writeUint(both);
               w.writeUint(r.readUint());
            }
            if(extras)
            {
               var has:Boolean = r.ReceiveBool();
               w.SendBool(has);
               if(has)
               {
                  w.SendUnsignedShort(r.ReceiveUnsignedShort());
                  w.writeUint(r.readUint());
                  w.writeUint(r.readUint());
               }
            }
         }
         var rest:int = int(r.payload.mByteList.length) * 8 - int(r.payload.mReadBitIndex);
         if(rest >= 8 && r.readUint() == ITEMS_MARK)
         {
            return r.readUint();
         }
         return 0;
      }

      public static function inputsPacket(batch:Array, type:int = INPUTS) : NetPacket
      {
         var p:NetPacket = new NetPacket(type);
         p.writeUint(batch.length);
         for each(var r:Array in batch)
         {
            p.SendBits(4,uint(r[1]));
            p.writeUint(uint(r[0]));
            p.SendBits(14,uint(r[2]));
         }
         return type == INPUTS ? readable(p) : p;
      }

      public static const TICKET:int = 2420;
      public static const UP_START:int = 11080;
      public static const UP_INPUTS:int = 11081;
      public static const UP_END:int = 11082;
      public static const ROOM:int = 2445;
      public static const LEFT_ROOM:int = 2412;
      public static const SPECTATING:uint = 262144;

      private static var registered:Boolean = false;
      private static var hosting:Boolean = false;
      private static var offered:Boolean = false;
      private static var sentAt:Object = {};
      private static var lastIn:Object = {};
      private static var lastUp:Number = 0;
      public static const HEARTBEAT:int = 250;
      public static var uploaded:uint = 0;
      public static var uploadedRows:uint = 0;

      public static function register() : void
      {
         if(registered)
         {
            return;
         }
         registered = true;
         Hooks.packetReceived.add(onPacket);
      }

      private static function onPacket(packet:Object) : Boolean
      {
         if(int(packet.type) == START)
         {
            return remapStart(NetPacket(packet));
         }
         if(int(packet.type) == ROOM || int(packet.type) == LEFT_ROOM)
         {
            earlyEnd = -1;
            leaveSpectatedMatch();
            return false;
         }
         if(int(packet.type) == ABRUPT && spectating())
         {
            earlyEnd = Number(NetPacket(packet).readUint());
            if(!watchingEnd)
            {
               watchingEnd = true;
               Hooks.frameStarting.add(checkEnd);
            }
            PrivateServer.log("spectate: the host left the match early; watching up to " + uint(earlyEnd) + " ms, then the room");
            return true;
         }
         if(int(packet.type) != TICKET || PrivateServer.host == null)
         {
            return false;
         }
         var n:NetPacket = NetPacket(packet);
         var player:uint = n.readUint();
         var host:String = n.readString();
         var port:uint = n.ReceiveUnsignedShort();
         var ticket:String = n.readString();
         var extra:uint = n.readUint();
         var w:NetPacket = new NetPacket(TICKET);
         w.writeUint(player);
         w.writeString(host != "" ? host : PrivateServer.host);
         w.SendUnsignedShort(port != 0 ? port : PrivateServer.port);
         w.writeString(ticket);
         w.writeUint(extra);
         var r:NetPacket = readable(w);
         startRejoin(ticket.indexOf(REJOIN_PREFIX) == 0);
         PrivateServer.log("spectate: 2420 for room " + extra + ", connecting to " + (host != "" ? host : PrivateServer.host) +
            ":" + (port != 0 ? port : PrivateServer.port) + (rejoining ? " (rejoining this PC's own match)" : ""));
         Object(GameApp.mainInstance).game.linkUpdater.ReadSpectateSuccess(r);
         r.DestroyPacket();
         return true;
      }

      public static const REJOIN_PREFIX:String = "rejoin-";
      public static const CAUGHT_UP_GAP:int = HEARTBEAT + 50;
      public static const CAUGHT_UP_FOR:int = 500;
      public static var rejoining:Boolean = false;
      public static var caughtUpAt:Number = -1;
      private static var rejoinSince:int = 0;
      private static var closeSince:int = -1;
      private static var rejoinLogAt:int = 0;
      private static var rejoinSeen:Boolean = false;
      private static var lastStepped:Number = 0;
      private static var rejoinHooked:Boolean = false;
      private static var savedDelay:int = -1;

      private static function startRejoin(on:Boolean) : void
      {
         restoreDelay();
         if(on)
         {
            savedDelay = int(GameUtil.SPECTATE_PLAYBACK_DELAY);
            GameUtil.SPECTATE_PLAYBACK_DELAY = 0;
         }
         rejoining = on;
         caughtUpAt = -1;
         closeSince = -1;
         rejoinSeen = false;
         lastStepped = 0;
         rejoinSince = rejoinLogAt = getTimer();
         if(on && !rejoinHooked)
         {
            rejoinHooked = true;
            Hooks.frameStarting.add(checkRejoin);
         }
      }

      private static function restoreDelay() : void
      {
         if(savedDelay >= 0)
         {
            GameUtil.SPECTATE_PLAYBACK_DELAY = uint(savedDelay);
            savedDelay = -1;
         }
      }

      private static function stopRejoin(why:String) : void
      {
         restoreDelay();
         if(rejoinHooked)
         {
            rejoinHooked = false;
            Hooks.frameStarting.remove(checkRejoin);
         }
         if(why != null)
         {
            PrivateServer.log("rejoin: " + why);
         }
      }

      private static function checkRejoin() : void
      {
         try
         {
            var now:int = getTimer();
            if(!spectating())
            {
               if(rejoinSeen)
               {
                  rejoining = false;
                  stopRejoin("the spectated match ended before it caught up");
               }
               else if(now - rejoinSince > 30000)
               {
                  rejoining = false;
                  stopRejoin("the spectated match never started");
               }
               return;
            }
            var core:Object = Object(GameApp.mainInstance).game;
            var stepped:Number = Number(core.mServerTimeThisTick);
            var newest:Number = Number(core.mResyncThisTime);
            var gap:Number = newest - stepped;
            if(uint(core.gameState) == 2 || stepped + 1000 < lastStepped)
            {
               rejoining = false;
               stopRejoin("the spectated match ended (state " + uint(core.gameState) + ", stream " + uint(newest) +
                  " ms) before it caught up");
               return;
            }
            lastStepped = stepped;
            if(!rejoinSeen)
            {
               rejoinSeen = true;
               PrivateServer.log("rejoin: catching up from " + uint(stepped) + " ms, stream at " + uint(newest) + " ms");
            }
            if(now - rejoinLogAt >= 1000)
            {
               rejoinLogAt = now;
               PrivateServer.log("rejoin: stepped " + uint(stepped) + " ms, stream " + uint(newest) + " ms, gap " + int(gap) + " ms");
            }
            if(gap > CAUGHT_UP_GAP)
            {
               closeSince = -1;
               return;
            }
            if(closeSince < 0)
            {
               closeSince = now;
            }
            else if(now - closeSince >= CAUGHT_UP_FOR)
            {
               caughtUpAt = stepped;
               stopRejoin("caught up at " + uint(stepped) + " ms (stream " + uint(newest) + " ms), " +
                  ((now - rejoinSince) / 1000).toFixed(1) + " s after the ticket");
            }
         }
         catch(e:Error)
         {
            rejoining = false;
            stopRejoin("catch-up check failed (" + e.message + ")");
         }
      }

      public static const ABRUPT:int = 10102;
      private static var earlyEnd:Number = -1;
      private static var watchingEnd:Boolean = false;

      private static function spectating() : Boolean
      {
         try
         {
            var mode:uint = uint(Object(GameApp.mainInstance).game.mGameState);
            return mode == SPECTATING || mode == 524288;
         }
         catch(e:Error)
         {
         }
         return false;
      }

      private static function checkEnd() : void
      {
         if(earlyEnd < 0)
         {
            return;
         }
         try
         {
            if(!spectating())
            {
               earlyEnd = -1;
               return;
            }
            var core:Object = Object(GameApp.mainInstance).game;
            var now:uint = uint(core.mServerTimeThisTick);
            now -= now % 16;
            if(now > earlyEnd)
            {
               PrivateServer.log("spectate: reached the early end at " + now + " ms; back to the room");
               earlyEnd = -1;
               core.EndStateSpectate();
            }
         }
         catch(e:Error)
         {
            earlyEnd = -1;
            PrivateServer.log("spectate: the early end failed (" + e.message + ")");
         }
      }

      private static function leaveSpectatedMatch() : void
      {
         try
         {
            var core:Object = Object(GameApp.mainInstance).game;
            var mode:uint = uint(core.mGameState);
            if(mode != SPECTATING && mode != 524288 && mode != 2097152)
            {
               return;
            }
            core.CloseSpectateServerConn();
            core.mGameState = 8;
            core.setGameState(0);
            core.EndMatch();
            PrivateServer.log("spectate: the room again; the spectated match (mode " + mode + ") ended");
         }
         catch(err:Error)
         {
            PrivateServer.log("spectate: ending the spectated match failed (" + err.message + ")");
         }
      }

      public static function hostFrame(core:Object, start:Number, through:Number) : void
      {
         try
         {
            if(!offered)
            {
               offered = true;
               sentAt = {};
               lastIn = {};
               lastUp = 0;
               uploaded = uploadedRows = 0;
               hosting = offerStart(core);
            }
            if(!hosting || through < 0)
            {
               return;
            }
            var limit:Number = Math.min(start + through,Number(core.mServerTimeLastTick));
            var base:Number = start - 16;
            var batch:Array = [];
            for each(var p:Object in core.mEntities)
            {
               var hist:Object = p.mPlayerInput != null ? p.mPlayerInput.mConfirmedInputs : null;
               if(hist == null)
               {
                  continue;
               }
               var ent:uint = uint(p.mEntID);
               var after:Number = sentAt[ent] != null ? Number(sentAt[ent]) : -1;
               var i:int = int(hist.length) - 1;
               while(i >= 0 && Number(hist[i].mInputTime) > after)
               {
                  i--;
               }
               var newest:Number = after;
               for(i++; i < int(hist.length); i++)
               {
                  var t:Number = Number(hist[i].mInputTime);
                  if(t > limit)
                  {
                     break;
                  }
                  batch.push([t <= base ? 0 : uint(t - base),ent,uint(hist[i].mInputData)]);
                  lastIn[ent] = uint(hist[i].mInputData);
                  newest = t;
               }
               sentAt[ent] = newest;
            }
            var now:Number = limit - base;
            if(batch.length == 0)
            {
               if(now - lastUp < HEARTBEAT)
               {
                  return;
               }
               for each(p in core.mEntities)
               {
                  ent = uint(p.mEntID);
                  batch.push([uint(now),ent,lastIn[ent] != null ? uint(lastIn[ent]) : 0]);
               }
               if(batch.length == 0)
               {
                  return;
               }
            }
            for each(var row:Array in batch)
            {
               lastUp = Math.max(lastUp,Number(row[0]));
            }
            batch.sortOn([0,1],[Array.NUMERIC,Array.NUMERIC]);
            var up:NetPacket = inputsPacket(batch,UP_INPUTS);
            core.sendToServer(up);
            up.DestroyPacket();
            uploaded++;
            uploadedRows += batch.length;
         }
         catch(err:Error)
         {
            hosting = false;
            PrivateServer.log("spectate: upload stopped (" + err.message + ")");
         }
      }

      private static function offerStart(core:Object) : Boolean
      {
         var recorder:Object = core.mReplayWrite;
         var stream:Object = recorder != null ? recorder.mBitStream : null;
         if(stream == null || stream.mByteList == null || stream.mByteList.length == 0)
         {
            PrivateServer.log("spectate: no replay recorder in this match; nothing offered");
            return false;
         }
         var bytes:ByteArray = new ByteArray();
         bytes.writeBytes(stream.mByteList,0,stream.mByteList.length);
         bytes.position = 0;
         var bits:BitStream = new BitStream(bytes);
         var header:ReplayData = new ReplayData();
         header.ReadFromBitStream("[sdr]spectate",bits,false);
         bits.DestroyBitStream();
         if(header.mLeveltype == null || header.mEntIDList.length == 0)
         {
            PrivateServer.log("spectate: the recorder's header didn't read back; nothing offered");
            return false;
         }
         var up:NetPacket = startPacket(header.mRandomSeed,header.mLeveltype.mLevelID,0,header.mGameSettings,header.mGameSettings.NumberOfHeroesPerPlayer(),
            header.mEntIDList,header.var_14924,header.mCharacterName,header.mPlayerDataList,UP_START);
         core.sendToServer(up);
         up.DestroyPacket();
         PrivateServer.log("spectate: match set-up offered (seed " + header.mRandomSeed + ", level " + header.mLeveltype.mLevelID +
            ", " + header.mEntIDList.length + " players)");
         return true;
      }

      public static function resumeAt(core:Object, start:Number, at:Number) : void
      {
         offered = true;
         sentAt = {};
         lastIn = {};
         for each(var p:Object in core.mEntities)
         {
            var ent:uint = uint(p.mEntID);
            sentAt[ent] = at;
            if(p.mPlayerInput != null)
            {
               lastIn[ent] = RemoteInput.bitsAt(p.mPlayerInput,uint(at));
            }
         }
         lastUp = at - (start - 16);
         uploaded = uploadedRows = 0;
         hosting = offerStart(core);
      }

      public static function hostEnd(abrupt:Boolean = false) : void
      {
         if(hosting)
         {
            try
            {
               var core:Object = Object(GameApp.mainInstance).game;
               var up:NetPacket = new NetPacket(UP_END);
               up.SendBool(abrupt);
               up.writeUint(uint(lastUp));
               core.sendToServer(up);
               up.DestroyPacket();
            }
            catch(err:Error)
            {
            }
            PrivateServer.log("spectate: " + uploaded + " input batches (" + uploadedRows + " rows) uploaded this match" +
               (abrupt ? "; it ended early, spectators stop at " + uint(lastUp) + " ms" : ""));
         }
         hosting = offered = false;
      }
   }
}
