package bh.platform.net
{
   import bh.platform.OnlineTraining;
   import bh.platform.Platform;

   public final class PeerTraining
   {
      private static const SLOTS:int = 5;

      public function PeerTraining()
      {
      }

      private static const TRAINING_MODE:uint = 32768;

      public static function game() : Object
      {
         try
         {
            return Object(GameApp.mainInstance).game;
         }
         catch(e:Error)
         {
         }
         return null;
      }

      public static function myId() : uint
      {
         var core:Object = game();
         return core != null ? uint(core.var_14924) : 0;
      }

      public static function inMatch() : Boolean
      {
         var core:Object = game();
         return core != null && uint(core.gameState) == Platform.MATCH_RUNNING;
      }

      public static function leaveMatch() : void
      {
         if(inMatch())
         {
            ScreenManager.screenPause.LeaveMatch(null,0,0);
         }
      }

      public static function maps() : Array
      {
         var core:Object = game();
         var out:Array = [];
         var seen:Object = {};
         var list:Object = core != null ? core.mCustomGameData.GetLevelOptions() : null;
         for(var i:int = 0; list != null && i < int(list.length); i++)
         {
            var level:Object = list[i];
            if(level == null || seen[uint(level.mLevelID)])
            {
               continue;
            }
            seen[uint(level.mLevelID)] = true;
            out.push([uint(level.mLevelID),String(level.mDisplayName || level.mLevelID),String(level.mThumbnail || ""),
               setsOf(String(level.mLevelName))]);
         }
         out.sort(function(a:Array, b:Array):int
         {
            return String(a[1]) < String(b[1]) ? -1 : (String(a[1]) > String(b[1]) ? 1 : 0);
         });
         return out;
      }

      private static var setsByLevel:Object = null;

      private static function setsOf(levelName:String) : Array
      {
         if(setsByLevel == null)
         {
            setsByLevel = {};
            var all:Object = LevelSetType.var_6120;
            for(var i:int = 0; all != null && i < int(all.length); i++)
            {
               var set:Object = all[i];
               var label:String = setLabel(set);
               var names:Object = set.mLevelTypeNames;
               for(var j:int = 0; names != null && j < int(names.length); j++)
               {
                  var key:String = String(names[j]);
                  var list:Array = setsByLevel[key] || (setsByLevel[key] = []);
                  if(list.indexOf(label) < 0)
                  {
                     list.push(label);
                  }
               }
            }
         }
         var sets:Array = setsByLevel[levelName] as Array || [];
         return sets;
      }

      private static function setLabel(set:Object) : String
      {
         var label:String = null;
         try
         {
            label = set.mDisplayNameKey ? String(class_262.method_2851(set.mDisplayNameKey)) : null;
         }
         catch(e:Error)
         {
         }
         return label && label != set.mDisplayNameKey ? label : String(set.mLevelSetName);
      }

      public static function currentMap() : String
      {
         var level:Object = LevelType.gLevelById[levelId()];
         return level != null ? String(level.mDisplayName || levelId()) : "";
      }

      public static function currentRecords() : Array
      {
         var core:Object = game();
         var out:Array = [];
         var members:Object = core.mCustomGameData.mPlayers;
         var players:Object = core.mEntities;
         var bots:Array = [];
         var humans:Object = {};
         for(var j:int = 0; players != null && j < int(players.length); j++)
         {
            if(players[j].mBrain != null)
            {
               bots.push(players[j]);
            }
            else
            {
               humans[uint(players[j].var_14924)] = players[j];
            }
         }
         var bot:int = 0;
         for(var i:int = 0; i < int(members.length); i++)
         {
            var m:Object = members[i];
            if(m != null)
            {
               out.push(asPlaying(record(m),m.IsABot() ? (bot < bots.length ? bots[bot++] : null) : humans[uint(m.var_14924)]));
            }
         }
         return out;
      }

      public static function stopIfIdle() : void
      {
         if(SimRandom.active && !OnlineTraining.active)
         {
            SimRandom.stop();
         }
      }

      public static function offlineId(id:uint) : void
      {
         var core:Object = game();
         if(core == null || uint(core.var_14924) != 0 || id == 0)
         {
            return;
         }
         var members:Object = core.mCustomGameData.mPlayers;
         for(var i:int = 0; i < int(members.length); i++)
         {
            if(members[i] != null && !members[i].IsABot() && uint(members[i].var_14924) == 0)
            {
               members[i].var_14924 = id;
            }
         }
         core.var_14924 = id;
         PrivateServer.log("peer training: offline, playing as id " + id);
      }

      public static function describe() : String
      {
         var core:Object = game();
         if(core == null)
         {
            return "no game";
         }
         var out:Array = [];
         var players:Object = core.mEntities;
         for(var i:int = 0; players != null && i < int(players.length); i++)
         {
            var p:Object = players[i];
            out.push(uint(p.var_14924) + (p.mBrain != null ? " bot" : "") + " " + (p.mHeroType != null ? p.mHeroType.mHeroName : "?") +
               " at " + Number(p.get_mPhysPosX()).toFixed(0) + "," + Number(p.get_mPhysPosY()).toFixed(0));
         }
         return "me " + core.var_14924 + ", training " + OnlineTraining.active + ", " + out.join("; ");
      }

      public static function notReady() : String
      {
         var core:Object = game();
         if(core == null)
         {
            return "the game isn't ready";
         }
         if(OnlineTraining.active)
         {
            return "online training is already running";
         }
         var mode:uint = uint(core.mGameState);
         if((mode & 32) != 0)
         {
            mode = uint(core.mGameStateBeforePause);
         }
         if(!Platform.matchRunning || (mode & TRAINING_MODE) == 0)
         {
            return "start Training first";
         }
         var members:Object = core.mCustomGameData.mPlayers;
         var humans:int = 0;
         for(var i:int = 0; i < int(members.length); i++)
         {
            if(members[i] != null && !members[i].IsABot())
            {
               humans++;
            }
         }
         if(humans != 1)
         {
            return "online training needs a Training session with one player";
         }
         return null;
      }

      public static function levelId() : uint
      {
         var core:Object = game();
         var level:Object = core != null ? core.mCustomGameData.GetLevelToLoad() : null;
         return level != null ? uint(level.mLevelID) : 0;
      }

      public static function localRecords(core:Object = null) : Array
      {
         core = core || game();
         var out:Array = [];
         var members:Object = core.mCustomGameData.mPlayers;
         var players:Object = core.mEntities;
         var mine:Object = null;
         var bots:Array = [];
         for(var j:int = 0; players != null && j < int(players.length); j++)
         {
            var pl:Object = players[j];
            if(pl.mBrain != null)
            {
               bots.push(pl);
            }
            else if(uint(pl.var_14924) == uint(core.var_14924))
            {
               mine = pl;
            }
         }
         var bot:int = 0;
         for(var i:int = 0; i < int(members.length); i++)
         {
            var m:Object = members[i];
            if(m == null)
            {
               continue;
            }
            if(m.IsABot())
            {
               out.push(asPlaying(record(m),bot < bots.length ? bots[bot] : null));
               bot++;
            }
            else if(uint(m.var_14924) == uint(core.var_14924))
            {
               out.push(asPlaying(record(m),mine));
            }
         }
         return out;
      }

      private static function asPlaying(r:Array, player:Object) : Array
      {
         if(player == null || player.mHeroType == null)
         {
            return r;
         }
         var costume:Object = player.mCostumeType;
         if(costume != null && costume.var_9323 && player.var_10958 != null)
         {
            costume = player.var_10958[0];
         }
         var slot:int = Math.max(0,Math.min(SLOTS - 1,int(r[19])));
         var look:uint = HeroType.method_5732(player.mHeroType,costume);
         r[22][slot][4] = look;
         r[23][0] = look;
         if(costume != null)
         {
            r[22][slot][6] = uint(costume.mCostumeID);
            r[23][1] = uint(costume.mCostumeID);
         }
         if(player.mColorScheme != null)
         {
            r[9] = uint(player.mColorScheme.mColorSchemeID);
            r[23][2] = uint(player.mColorScheme.mColorSchemeID);
         }
         return r;
      }

      public static function record(member:Object) : Array
      {
         var slots:Array = [];
         for(var i:int = 0; i < SLOTS; i++)
         {
            var s:Object = member.mHeroDataList[i];
            slots.push([s.mbRandom ? 1 : 0,uint(s.mXPPercent),uint(s.mWeaponSkinValues),uint(s.mRuneIndex),uint(s.var_12052),uint(s.mHeroLevel),
               uint(s.mCostumeID)]);
         }
         var stats:Object = member.var_9643;
         return [uint(member.var_12739),uint(member.var_14924),String(member.var_6422 != null ? member.var_6422.mCharName : ""),
            String(member.clanName != null ? member.clanName.mCharName : ""),uint(member.var_2876),uint(member.var_7757),
            uint(member.var_9516),String(member.var_7708 || ""),uint(member.mTeam),uint(member.mColorID),int(member.mBotDifficulty),
            uint(member.mSpawnbotID),uint(member.var_13173),uint(member.var_9062),uint(member.var_6725),uint(member.var_14885),
            uint(member.mAvatarID),uint(member.var_7736),uint(member.mOrderID),uint(member.mPendingRelayIdx),int(member.var_8217),
            [uint(stats.var_13605),uint(stats.var_11217),uint(stats.var_4446)],slots,
            [member.mPendingHero != null ? uint(member.mPendingHero.var_12052) : 0,member.mPendingCostume != null ? uint(member.mPendingCostume.mCostumeID) : 0,
            member.mPendingColor != null ? uint(member.mPendingColor.mColorSchemeID) : 0,uint(member.mPendingRuneIndex),uint(member.mPendingWeaponSkinValues),
            uint(member.mPendingSpawnbotID),uint(member.var_5473),uint(member.var_12342)]];
      }

      private static function build(core:Object, r:Array) : Object
      {
         var m:Object = new CustomGamePlayer(core,String(r[2]),uint(r[1]),uint(r[6]),String(r[7]),String(r[3]),uint(r[4]),uint(r[5]));
         m.var_12739 = uint(r[0]);
         m.mTeam = uint(r[8]);
         m.mColorID = uint(r[9]);
         m.mBotDifficulty = int(r[10]);
         m.mSpawnbotID = uint(r[11]);
         m.var_13173 = uint(r[12]);
         m.var_9062 = uint(r[13]);
         m.var_6725 = uint(r[14]);
         m.var_14885 = uint(r[15]);
         m.mAvatarID = uint(r[16]);
         m.var_7736 = uint(r[17]);
         m.mOrderID = uint(r[18]);
         m.mPendingRelayIdx = uint(r[19]);
         m.var_8217 = int(r[20]);
         m.var_9643.var_13605 = uint(r[21][0]);
         m.var_9643.var_11217 = uint(r[21][1]);
         m.var_9643.var_4446 = uint(r[21][2]);
         look(m,r);
         var view:Array = r[23];
         m.mPendingRuneIndex = uint(view[3]);
         m.mPendingWeaponSkinValues = uint(view[4]);
         m.mPendingSpawnbotID = uint(view[5]);
         m.var_5473 = uint(view[6]);
         m.var_12342 = uint(view[7]);
         m.var_3667 = true;
         return m;
      }

      private static function look(m:Object, r:Array) : void
      {
         m.mColorID = uint(r[9]);
         for(var i:int = 0; i < SLOTS; i++)
         {
            var s:Object = m.mHeroDataList[i];
            var v:Array = r[22][i];
            s.mbRandom = int(v[0]) != 0;
            s.mXPPercent = uint(v[1]);
            s.mWeaponSkinValues = uint(v[2]);
            s.mRuneIndex = uint(v[3]);
            s.var_12052 = uint(v[4]);
            s.mHeroLevel = uint(v[5]);
            s.mCostumeID = uint(v[6]);
         }
         var view:Array = r[23];
         m.mPendingHero = uint(view[0]) != 0 ? HeroType.var_2197.method_5042(uint(view[0])) : null;
         m.mPendingCostume = uint(view[1]) != 0 ? CostumeType.gCostumeById[uint(view[1])] : null;
         m.mPendingColor = uint(view[2]) != 0 ? ColorSchemeType.gColorSchemeById[uint(view[2])] : null;
      }

      public static function apply(core:Object, records:Array) : void
      {
         core = core || game();
         var members:Object = core.mCustomGameData.mPlayers;
         var mine:Object = null;
         for(var i:int = 0; i < int(members.length); i++)
         {
            if(members[i] != null && !members[i].IsABot() && uint(members[i].var_14924) == uint(core.var_14924))
            {
               mine = members[i];
            }
         }
         var list:Array = [];
         for each(var r:Array in records)
         {
            if(uint(r[0]) != 3 && uint(r[1]) == uint(core.var_14924) && mine != null)
            {
               mine.mInputIndex = 0;
               look(mine,r);
               list.push(mine);
            }
            else
            {
               var m:Object = build(core,r);
               m.mInputIndex = uint(r[0]) == 3 ? 0 : uint(-1);
               list.push(m);
            }
         }
         members.length = 0;
         for each(var entry:Object in list)
         {
            members.push(entry);
         }
      }

      public static function launch(core:Object, room:uint, seed:uint, levelID:uint) : Boolean
      {
         core = core || game();
         var level:Object = LevelType.gLevelById[levelID];
         if(level == null)
         {
            PrivateServer.log("peer training " + room + " refused unknown level " + levelID);
            return false;
         }
         core.mOnlineGroupType = 0;
         P2PSession.begin(room,uint(core.var_14924),core);
         core.mCustomGameData.mTargetLevelType = level;
         MathUtil.var_5720.Seed(seed);
         SimRandom.start(seed);
         CheckpointExtras.reset();
         PrivateServer.log("peer training " + room + " launching level " + levelID + " from shared seed " + seed);
         alignColours(core.mCustomGameData.mPlayers);
         OnlineTraining.launch(core);
         remotePlayers(core,uint(core.var_14924));
         sharedKeys(core,seed);
         PrivateServer.log("peer training " + room + " local match seed " + core.mRandomSeed);
         return true;
      }

      public static function alignColours(members:Object) : void
      {
         for(var i:int = 0; i < int(members.length); i++)
         {
            try
            {
               var m:Object = members[i];
               if(!m.IsABot() && m.mPendingColor != null && uint(m.mPendingColor.mColorSchemeID) != uint(m.mColorID))
               {
                  PrivateServer.log("P2P colour of player " + m.var_14924 + ": " + m.mColorID + " -> " + m.mPendingColor.mColorSchemeID);
                  m.SetColor(uint(m.mPendingColor.mColorSchemeID),true);
               }
            }
            catch(e:Error)
            {
            }
         }
      }

      public static function remotePlayers(core:Object, me:uint) : uint
      {
         var local:uint = 0;
         var players:Object = core.mEntities;
         for(var i:int = 0; i < int(players.length); i++)
         {
            var p:Object = players[i];
            if(uint(p.var_14924) == me && local == 0)
            {
               local = uint(p.mEntID);
            }
            var f:uint = uint(p.mEntFlags);
            if(uint(p.var_14924) != me && (f & 8) != 0 && (f & (32 | 128)) == 0)
            {
               p.mEntFlags = (f & ~8) | 4;
            }
         }
         return local;
      }

      public static function sharedKeys(core:Object, seed:uint) : void
      {
         var players:Object = core.mEntities;
         var keys:Random = new Random();
         var drifted:Array = [];
         for(var i:int = 0; i < int(players.length); i++)
         {
            var p:Object = players[i];
            keys.Seed(uint(seed ^ 0x6A4B3C2D ^ uint(uint(p.var_14924) * 2654435761)));
            var key:uint = keys.Rand();
            var unset:Boolean = uint(p.var_6449) == 0;
            var value:uint = unset ? key : uint(p.method_5784());
            if(unset)
            {
               drifted.push(uint(p.var_14924) + ":" + uint(p.m3OUXkhECurrentAerialJumpCount_key).toString(16));
            }
            p.m3OUXkhECurrentAerialJumpCount_key = key;
            p.method_3385(value);
         }
         var general:Random = MathUtil.var_5720;
         var h:uint = uint(2166136261 ^ general.var_12964);
         for(var w:int = 0; w < 16; w++)
         {
            h = uint((h ^ general.var_12739[w]) * 16777619);
         }
         PrivateServer.log("P2P shared player keys set; the build's own keys " + drifted.join(" ") +
            ", general generator after the build " + h.toString(16));
      }
   }
}
