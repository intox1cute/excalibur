package bh.platform.net
{
   import bh.platform.ErrorLog;
   import bh.platform.Hooks;
   import bh.platform.OnlineTraining;
   import bh.platform.RatingExtras;
   import bh.platform.RatingTags;
   import bh.platform.ReplayKeep;
   import flash.display.Shape;
   import flash.events.Event;
   import flash.utils.getTimer;

   public final class P2PMatch
   {
      public static const START_DETAILS:int = 11004;

      public static const START_LOCAL:int = 11005;
      public static const LEVEL_SELECT_OPEN:int = 2460;

      public static const MATCH_FOUND:int = 11020;

      private static var registered:Boolean = false;

      public static var queueMatch:Object = null;

      private static var waiting:Array = null;

      private static var waitingSince:int = 0;

      private static var ticker:Shape = null;

      private static const ROULETTE_WAIT:int = 8000;

      public function P2PMatch()
      {
      }

      public static function register() : void
      {
         if(registered)
         {
            return;
         }
         registered = true;
         Hooks.packetReceived.add(onPacket);
         Hooks.gameStateChanging.add(onState);
      }

      private static function onState(from:uint, to:uint) : void
      {
         if(to != MatchReport.END_STATE || from != 6)
         {
            return;
         }
         try
         {
            var core:Object = Object(GameApp.mainInstance).game;
            var board:Object = ScreenManager.screenScoreboard;
            var wasQueue:Boolean = queueRunning;
            queueRunning = false;
            if(!wasQueue || uint(core.mOnlineGroupType) != 1 || board == null)
            {
               return;
            }
            var missions:Boolean = Boolean(core.mMissionManager.mbMissionRewardsIncoming);
            core.mMissionManager.mbMissionRewardsIncoming = false;
            board.mGameState = 4;
            board.method_4330();
            var oldEntity:uint = uint(core.mClientEntID);
            core.mClientEntID = localEntity;
            board.GetClientEntityDisplayData(board.mPostgameData);
            core.mClientEntID = oldEntity;
            PrivateServer.log("queue match end: the scoreboard's online pages " + board.var_462.join(",") + " (" +
               int(core.mMissionManager.mRewardDataList.length) + " progression records so far" + (missions ? ", missions flag cleared" : "") + ")");
         }
         catch(e:Error)
         {
            PrivateServer.log("queue match end: could not add the online pages (" + e.message + ")");
         }
      }

      public static function sendStartDetails() : void
      {
         try
         {
            var core:Object = Object(GameApp.mainInstance).game;
            var level:Object = core.mCustomGameData.GetLevelToLoad();
            if(level == null || uint(level.mLevelID) == 0)
            {
               PrivateServer.log("could not start P2P match: the lobby selected no level");
               return;
            }
            if(queueMatch == null)
            {
               RoomNet.hostStarting(core);
            }
            var packet:NetPacket = new NetPacket(START_DETAILS);
            packet.writeUint(uint(level.mLevelID));
            var candidates:Object = core.mCustomGameData.GetLevelOptions();
            var n:int = int(candidates.length);
            packet.writeUint(uint(n));
            for(var i:int = 0; i < n; i++)
            {
               packet.writeUint(uint(candidates[i].mLevelID));
            }
            packet.writeUint(LevelType.RANDOM_LEVEL != null ? uint(LevelType.RANDOM_LEVEL.mLevelID) : 0);
            packet.writeUint(OnlineTraining.startFlags());
            core.sendToServer(packet);
            packet.DestroyPacket();
            PrivateServer.log("sent P2P start level " + uint(level.mLevelID) + " and " + n + " level select candidates" +
               (OnlineTraining.requested ? ", as Training" : ""));
         }
         catch(e:Error)
         {
            PrivateServer.log("could not send P2P start details: " + e.message);
         }
      }

      private static function onPacket(packet:Object) : Boolean
      {
         if(packet != null && packet.type == MATCH_FOUND)
         {
            matchFound(packet);
            return true;
         }
         if(packet != null && packet.type == LEVEL_SELECT_OPEN && queueMatch == null)
         {
            try
            {
               var lcore:Object = Object(GameApp.mainInstance).game;
               P2PSession.prepare(uint(lcore.mCustomGameData.mGameName),uint(lcore.var_14924),lcore);
            }
            catch(e0:Error)
            {
               PrivateServer.log("P2P: no ping during the map vote: " + e0.message);
            }
            return false;
         }
         if(packet == null || packet.type != START_LOCAL)
         {
            return false;
         }
         try
         {
            var room:uint = packet.readUint();
            var seed:uint = packet.readUint();
            var levelID:uint = packet.readUint();
            var flags:uint = OnlineTraining.readFlags(packet);
            if(levelSelectShowing())
            {
               waiting = [room,seed,levelID,flags];
               waitingSince = getTimer();
               if(ticker == null)
               {
                  ticker = new Shape();
               }
               ticker.addEventListener(Event.ENTER_FRAME,onWaitFrame);
               PrivateServer.log("P2P room " + room + " starts on level " + levelID + " after the level select");
               return true;
            }
            launch(room,seed,levelID,flags);
         }
         catch(e:Error)
         {
            PrivateServer.log("could not read P2P start: " + e.getStackTrace());
         }
         return true;
      }

      private static function matchFound(packet:Object) : void
      {
         try
         {
            var room:uint = packet.readUint();
            var host:uint = packet.readUint();
            var playlist:uint = packet.readUint();
            var known:Boolean = false;
            var matches:uint = 0;
            var wins:uint = 0;
            var bytes:Object = packet.payload.mByteList;
            var series:Object = {};
            var seriesGames:uint = 0;
            if(int(bytes.length) * 8 - int(packet.payload.mReadBitIndex) >= 8)
            {
               known = packet.ReceiveBool();
               matches = packet.readUint();
               wins = packet.readUint();
               if(int(bytes.length) * 8 - int(packet.payload.mReadBitIndex) >= 8)
               {
                  var n:uint = packet.readUint();
                  for(var i:uint = 0; i < n && i < 16; i++)
                  {
                     var pid:uint = packet.readUint();
                     var won:uint = packet.readUint();
                     series[pid] = won;
                     seriesGames += won;
                  }
               }
            }
            RatingTags.reset();
            RatingExtras.reset();
            if(int(bytes.length) * 8 - int(packet.payload.mReadBitIndex) >= 8)
            {
               var rn:uint = packet.readUint();
               for(var ri:uint = 0; ri < rn && ri < 16; ri++)
               {
                  var rid:uint = packet.readUint();
                  RatingTags.before[rid] = {"rating":packet.readUint(),"stars":packet.readUint(),"games":packet.readUint()};
               }
               if(int(bytes.length) * 8 - int(packet.payload.mReadBitIndex) >= 16)
               {
                  try
                  {
                     RatingTags.cards = JSON.parse(packet.readString());
                  }
                  catch(e3:Error)
                  {
                  }
               }
            }
            teamLeaders = null;
            if(int(bytes.length) * 8 - int(packet.payload.mReadBitIndex) >= 8)
            {
               var ln:uint = packet.readUint();
               for(var li:uint = 0; li < ln && li < 8; li++)
               {
                  var lteam:uint = packet.readUint();
                  var lpid:uint = packet.readUint();
                  teamLeaders = teamLeaders || {};
                  teamLeaders[lteam] = lpid;
               }
            }
            queueMatch = {"room":room,"playlist":playlist,"known":known,"matches":matches,"wins":wins,"series":series,
               "seriesGames":seriesGames};
            var core:Object = Object(GameApp.mainInstance).game;
            PrivateServer.log("queue match found: room " + room + ", playlist " + playlist + ", " + int(core.mCustomGameData.mPlayers.length)
               + " players, host " + host);
            core.mCustomGameData.mTargetLevelType = null;
            sendStartDetails();
            P2PSession.prepare(room,uint(core.var_14924),core);
         }
         catch(e:Error)
         {
            PrivateServer.log("could not read a queue match: " + e.getStackTrace());
         }
      }

      private static function levelSelectShowing() : Boolean
      {
         return ScreenManager.levelSelectScreen != null && ScreenManager.levelSelectScreen.isActive
            || ScreenManager.subScreenLevelRoulette != null && ScreenManager.subScreenLevelRoulette.isActive;
      }

      private static function onWaitFrame(e:Event) : void
      {
         var roulette:Boolean = ScreenManager.subScreenLevelRoulette != null && ScreenManager.subScreenLevelRoulette.isActive;
         if(roulette && getTimer() - waitingSince < ROULETTE_WAIT)
         {
            return;
         }
         ticker.removeEventListener(Event.ENTER_FRAME,onWaitFrame);
         var w:Array = waiting;
         waiting = null;
         if(w != null)
         {
            PrivateServer.log("P2P level select done after " + (getTimer() - waitingSince) + " ms" + (roulette ? " (roulette still showing)" : ""));
            launch(uint(w[0]),uint(w[1]),uint(w[2]),uint(w[3]));
         }
      }

      private static var localEntity:uint = 0;

      private static var queueRunning:Boolean = false;

      private static var launchLevel:Object = null;

      private static var teamLeaders:Object = null;

      public static function uniqueColours(core:Object) : void
      {
         if(launchLevel == null)
         {
            return;
         }
         var level:Object = launchLevel;
         launchLevel = null;
         try
         {
            var before:Array = [];
            var legends:Object = core.mEntities;
            for(var i:int = 0; i < int(legends.length); i++)
            {
               before.push(legends[i].mColorScheme != null ? uint(legends[i].mColorScheme.mColorSchemeID) : 0);
            }
            core.method_2770(uint(core.var_14924),core.mGameSettings,level,legends,null);
            var changed:Array = [];
            for(i = 0; i < int(legends.length); i++)
            {
               var now:uint = legends[i].mColorScheme != null ? uint(legends[i].mColorScheme.mColorSchemeID) : 0;
               if(now != uint(before[i]))
               {
                  changed.push(legends[i].var_14924 + ": " + before[i] + " -> " + now);
               }
            }
            PrivateServer.log("P2P unique colours: " + (changed.length > 0 ? changed.join(", ") : "no change"));
            if(teamLeaders != null)
            {
               teamColours(core,level);
            }
         }
         catch(e:Error)
         {
            ErrorLog.write("P2P unique colours: " + e);
         }
         teamLeaders = null;
      }

      private static function teamColours(core:Object, level:Object) : void
      {
         var legends:Object = core.mEntities;
         var me:uint = uint(core.var_14924);
         var mine:Object = null;
         for(var i:int = 0; i < int(legends.length); i++)
         {
            if(uint(legends[i].var_14924) == me)
            {
               mine = legends[i];
            }
         }
         if(mine == null || uint(mine.mTeam) == 0)
         {
            return;
         }
         var bans:Array = level != null ? level.var_2376 as Array : null;
         var usable:Function = function(c:Object, not:Object):Boolean
         {
            return c != null && c !== ColorSchemeType.NO_COLOR_SCHEME && uint(c.mColorSchemeID) != 0 && !(uint(c.mColorSchemeID) >= 128 && uint(c.mColorSchemeID) <= 144) && c !== not &&
               !(bans != null && MathUtil.CheckOwnsGeneralThing(bans,uint(c.mColorSchemeID)));
         };
         var own:Object = mine.mColorScheme;
         if(own == null || own === ColorSchemeType.NO_COLOR_SCHEME || uint(own.mColorSchemeID) == 0 ||
            uint(own.mColorSchemeID) >= 128 && uint(own.mColorSchemeID) <= 144)
         {
            own = usable(ColorSchemeType.gColorSchemeById[1],null) ? ColorSchemeType.gColorSchemeById[1] : ColorSchemeType.gColorSchemeById[2];
         }
         var leaderColour:Object = null;
         var others:Array = [];
         for(i = 0; i < int(legends.length); i++)
         {
            var l:Object = legends[i];
            if(uint(l.mTeam) == uint(mine.mTeam) || uint(l.mTeam) == 0)
            {
               continue;
            }
            if(uint(l.var_14924) == uint(teamLeaders[uint(l.mTeam)]))
            {
               leaderColour = l.mColorScheme;
            }
            else
            {
               others.push(l.mColorScheme);
            }
         }
         var enemy:Object = null;
         var plain:Array = uint(own.mColorSchemeID) == 2 ? [ColorSchemeType.gColorSchemeById[1],ColorSchemeType.gColorSchemeById[2]] :
            [ColorSchemeType.gColorSchemeById[2],ColorSchemeType.gColorSchemeById[1]];
         for(var id:int = 3; id < 400; id++)
         {
            plain.push(ColorSchemeType.gColorSchemeById[id]);
         }
         for each(var c:Object in [leaderColour].concat(others,plain))
         {
            if(usable(c,own))
            {
               enemy = c;
               break;
            }
         }
         var changed:Array = [];
         for(i = 0; i < int(legends.length); i++)
         {
            l = legends[i];
            var want:Object = uint(l.mTeam) == uint(mine.mTeam) ? own : (uint(l.mTeam) != 0 ? enemy : null);
            if(want != null && l.mColorScheme !== want)
            {
               changed.push(l.var_14924 + ": " + (l.mColorScheme != null ? l.mColorScheme.mColorSchemeID : 0) + " -> " + want.mColorSchemeID);
               l.AssignCostume(l.mCostumeType,want,true);
            }
         }
         PrivateServer.log("team colours: own team " + own.mColorSchemeID + ", other team " + (enemy != null ? enemy.mColorSchemeID : "-") +
            (changed.length > 0 ? " (" + changed.join(", ") + ")" : " (no change)"));
      }

      private static function dropRepeatedMembers(room:uint, members:Object) : void
      {
         var seen:Object = {};
         for(var i:int = int(members.length) - 1; i >= 0; i--)
         {
            var m:Object = members[i];
            if(m == null || m.IsABot())
            {
               continue;
            }
            var id:uint = uint(m.var_14924);
            if(seen[id])
            {
               members.splice(i,1);
               PrivateServer.log("P2P room " + room + ": player " + id + " was in the room's list twice; the older entry dropped");
               continue;
            }
            seen[id] = true;
         }
      }

      private static function launch(room:uint, seed:uint, levelID:uint, flags:uint = 0) : void
      {
         try
         {
            if(ScreenManager.subScreenLevelRoulette != null && ScreenManager.subScreenLevelRoulette.isActive)
            {
               ScreenManager.subScreenLevelRoulette.Hide();
            }
            if(ScreenManager.levelSelectScreen != null && ScreenManager.levelSelectScreen.isActive)
            {
               ScreenManager.levelSelectScreen.OnClose();
            }
            var level:Object = LevelType.gLevelById[levelID];
            if(level == null)
            {
               PrivateServer.log("P2P room " + room + " refused unknown level " + levelID);
               return;
            }

            var core:Object = Object(GameApp.mainInstance).game;
            core.mOnlineGroupType = queueMatch != null ? 1 : 0;
            queueRunning = queueMatch != null;
            var members:Object = core.mCustomGameData.mPlayers;
            dropRepeatedMembers(room,members);
            var localFound:Boolean = false;
            var others:int = 0;
            var bots:int = 0;
            for(var i:int = 0; i < int(members.length); i++)
            {
               var member:Object = members[i];
               if(member.IsABot())
               {
                  bots++;
               }
               else if(uint(member.var_14924) == uint(core.var_14924))
               {
                  member.mInputIndex = 0;
                  localFound = true;
               }
               else
               {
                  member.mInputIndex = uint(-1);
                  others++;
               }
            }
            if(localFound && others == 0 && bots == 0)
            {
               PrivateServer.log("P2P room " + room + " not started: no other player left in the room");
               core.ExitLevelSelect();
               if(ScreenBase.getFocusedScreen() === ScreenManager.levelSelectScreen)
               {
                  ScreenBase.setFocus(ScreenManager.screenSelectCharacter);
               }
               return;
            }
            if(!localFound)
            {
               PrivateServer.log("P2P room " + room + " has no lobby entry for local player " + core.var_14924);
               return;
            }

            P2PSession.begin(room,uint(core.var_14924),core);
            Rejoin.begin((flags & Rejoin.FLAG) != 0,room);
            MatchReport.started(room,seed);
            core.mCustomGameData.mTargetLevelType = level;
            MathUtil.var_5720.Seed(seed);
            SimRandom.start(seed);
            CheckpointExtras.reset();
            PrivateServer.log("P2P room " + room + " launching level " + levelID + " from shared seed " + seed +
               ((flags & OnlineTraining.TRAINING) != 0 ? " as Training" : ""));
            PeerTraining.alignColours(members);
            if((flags & OnlineTraining.TRAINING) != 0)
            {
               OnlineTraining.launch(core);
            }
            else
            {
               launchLevel = queueRunning ? level : null;
               core.BeginStateCouch(false,false,"excalibur");
               uniqueColours(core);
               if(queueRunning)
               {
                  core.mMissionManager.method_6425();
                  core.var_12248.method_5896(true);
               }
            }
            localEntity = PeerTraining.remotePlayers(core,uint(core.var_14924));
            PeerTraining.sharedKeys(core,seed);
            PrivateServer.log("P2P room " + room + " local match seed " + core.mRandomSeed);
         }
         catch(e:Error)
         {
            PrivateServer.log("could not launch P2P local match: " + e.getStackTrace());
         }
      }
   }
}
