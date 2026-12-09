package bh.platform
{
   import bh.platform.net.P2PSession;
   import bh.platform.net.TrainingSync;
   import haxe.ds.StringMap;

   public final class OnlineTraining
   {
      public static const TRAINING:uint = 1;

      public static const MARK:uint = 0x100;

      private static const TRAINING_MODE:uint = 32768;

      private static function get DISPLAY_ROWS() : Array
      {
         if(displayRows == null)
         {
            displayRows = rows(["Player_ShowHitboxes","Player_ShowHurtBoxes","Player_ShowSpawnPoints"]).concat([TrainingMenu.FIRST,TrainingMenu.FIRST + 1]);
         }
         return displayRows;
      }

      private static var displayRows:Array = null;
      private static var syncedRows:Array = null;
      private static var lookRows:Array = null;
      private static var controlRow:int = -2;

      private static function rows(names:Array) : Array
      {
         var out:Array = [];
         for each(var name:String in names)
         {
            var i:int = int(class_571.__constructs__.indexOf(name));
            if(i >= 0)
            {
               out.push(i);
            }
         }
         return out;
      }

      private static function get SYNCED_ROWS() : Array
      {
         if(syncedRows == null)
         {
            syncedRows = rows(["Player_SpawnWeapon","Player_SpawnGadget","Player_ShowDamage","Player_ShowImpulse",
               "Player_ShowStun","Player_ItemsToggle","Bot_SpawnWeapon","Bot_SpawnGadget","Bot_Difficulty","Bot_Constraint",
               "Bot_ReactionDodge","Bot_ReactionJump","Bot_ReactionAttack","Bot_SetDamage","Bot_HealthResetToggle",
               "Bot_PositionResetToggle","Bot_ResetMode"]);
         }
         return syncedRows;
      }

      private static function get LOOK_ROWS() : Array
      {
         if(lookRows == null)
         {
            lookRows = rows(["Player_Hero","Player_Costume","Player_Color","Bot_Hero","Bot_Costume"]);
         }
         return lookRows;
      }

      public static function get CONTROL_ROW() : int
      {
         if(controlRow == -2)
         {
            controlRow = int(class_571.__constructs__.indexOf("Bot_ControlBot"));
         }
         return controlRow;
      }

      private static var controlledBy:uint = 0;

      private static var applyingLook:Boolean = false;

      private static const LOOK_FIELDS:Array = [["var_4174","var_1117"],["var_6884","var_3018"],["var_9145","var_15184"],
         ["var_7862","var_14948"],["var_15390","var_3717"]];

      private static const HERO_FIELDS:Array = [0,3];

      private static function heroId(index:int) : int
      {
         var heroes:Object = HeroType.var_10844;
         return index >= 0 && index < int(heroes.length) ? int(heroes[index].var_12393) : -1;
      }

      private static function heroIndex(id:int) : int
      {
         var heroes:Object = HeroType.var_10844;
         for(var i:int = 0; i < int(heroes.length); i++)
         {
            if(int(heroes[i].var_12393) == id)
            {
               return i;
            }
         }
         return -1;
      }

      private static function lookValue(look:Array, i:int) : int
      {
         var value:int = int(look[i + 1]) == 0xFFFF ? -1 : int(look[i + 1]);
         return value >= 0 && HERO_FIELDS.indexOf(i) >= 0 ? heroIndex(value) : value;
      }


      private static var applying:Boolean = false;

      private static const SCREEN_DEFAULTS:Object = {"var_15138":false,"var_8650":false,"var_12926":false,
         "var_11913":false,"var_8125":false,"var_2832":false,"var_2835":true,"var_6602":false,"var_5434":false,
         "mPlayerWeaponSetting":0,"mEquipItemPlayerIdx":0,"mEquipItemBotIdx":0,"var_3054":0,"var_10813":0,"var_12755":0,"var_1075":0,"var_1677":0,
         "var_12994":0,"var_10595":0,"var_2972":0,"var_1595":0};

      public static var active:Boolean = false;

      private static var savedSettings:Object = null;

      private static var savedScreen:Object = null;

      private static var refusedShown:Boolean = false;

      public function OnlineTraining()
      {
      }

      public static function init() : void
      {
         Hooks.matchEnded.add(function(to:uint):void
         {
            finish();
         });
         Hooks.trainingRowChange.add(refusesRow);
         Hooks.keyDown.add(onKey);
      }

      private static function onKey(event:Object) : Boolean
      {
         if(!active || event == null || event.ctrlKey || event.altKey || event.shiftKey || !TrainingSync.usable)
         {
            return false;
         }
         var code:uint = uint(event.keyCode);
         if(code != 118 && code != 117 && code != 116)
         {
            return false;
         }
         try
         {
            TrainingSync.pauseKey(Object(GameApp.mainInstance).game,code == 118 ? "F7" : (code == 117 ? "F6" : "F5"),0);
         }
         catch(e:Error)
         {
            ErrorLog.write("online training: " + e + " " + e.getStackTrace());
         }
         return true;
      }

      public static function get requested() : Boolean
      {
         return ModSettings.flag("roomTraining",false);
      }

      public static function set requested(on:Boolean) : void
      {
         ModSettings.setFlag("roomTraining",on);
      }

      public static function startFlags() : uint
      {
         return MARK | (requested ? TRAINING : 0);
      }

      public static function readFlags(packet:Object) : uint
      {
         try
         {
            var bytes:Object = packet.payload.mByteList;
            var bitsLeft:int = int(bytes.length) * 8 - int(packet.payload.mReadBitIndex);
            if(bitsLeft < 8)
            {
               return 0;
            }
            var v:uint = packet.readUint();
            return (v & MARK) != 0 ? v & 0xFF : 0;
         }
         catch(e:Error)
         {
         }
         return 0;
      }

      public static function launch(core:Object) : void
      {
         finish();
         var screen:Object = ScreenManager.screenTrainingMenu;
         var settings:Object = core.mGameSettings;
         savedSettings = new GameSettings();
         savedSettings.CopyGameSettings(settings);
         var row:Object = trainingRow(settings);
         var roomMode:String = settings.mScoringType != null ? String(settings.mScoringType.mDefaultGameModeType) : "?";
         settings.LoadGameModeType(row);
         savedScreen = {};
         for(var field:String in SCREEN_DEFAULTS)
         {
            savedScreen[field] = screen[field];
            screen[field] = SCREEN_DEFAULTS[field];
         }
         active = true;
         refusedShown = false;
         controlledBy = 0;
         Platform.log("online training: " + row.var_11408 + " for a room in " + roomMode);
         core.KillReplayWrite();
         core.mGameState = TRAINING_MODE;
         core.BeginStateCouch(true,true,"training");
         screen.BeginTrainingMode();
      }

      private static function trainingRow(settings:Object) : Object
      {
         var rows:Object = GameModeType.var_8203;
         var mode:Object = settings.mScoringType;
         if(mode != null && mode !== ScoringType.GetScoringTypeByName(GameModeType.GAMEMODE_TRAINING.mScoringType))
         {
            for(var i:int = 0; i < int(rows.length); i++)
            {
               if(String(rows[i].var_11408).indexOf(TrainingModes.PREFIX) == 0 && ScoringType.GetScoringTypeByName(rows[i].mScoringType) === mode)
               {
                  return rows[i];
               }
            }
         }
         return GameModeType.GAMEMODE_TRAINING;
      }

      private static function finish() : void
      {
         if(!active)
         {
            return;
         }
         active = false;
         try
         {
            var core:Object = Object(GameApp.mainInstance).game;
            if(savedSettings != null)
            {
               core.mGameSettings.CopyGameSettings(savedSettings);
            }
            var screen:Object = ScreenManager.screenTrainingMenu;
            for(var field:String in savedScreen)
            {
               screen[field] = savedScreen[field];
            }
            Platform.log("online training ended: the room's settings and the Training screen's are back");
         }
         catch(e:Error)
         {
            ErrorLog.write("online training: " + e + " " + e.getStackTrace());
         }
         savedSettings = null;
         savedScreen = null;
      }

      public static function refuses(what:String) : Boolean
      {
         if(!active)
         {
            return false;
         }
         if(!refusedShown)
         {
            refusedShown = true;
            Platform.log("online training: the Training tools that change the match are off (every PC must play the same " +
               "match; first asked: " + what + ")");
         }
         return true;
      }

      public static function refusesRow(screen:Object, row:Object, direction:int) : Boolean
      {
         if(!active)
         {
            return false;
         }
         try
         {
            var index:int = int(row.var_5193.index);
            if(applying || DISPLAY_ROWS.indexOf(index) >= 0)
            {
               return false;
            }
            if((LOOK_ROWS.indexOf(index) >= 0 || index == CONTROL_ROW) && TrainingSync.usable)
            {
               return false;
            }
            if(SYNCED_ROWS.indexOf(index) >= 0 && TrainingSync.usable)
            {
               TrainingSync.queueLocal(screen.owner,index,direction);
               return true;
            }
            return refuses("Training setting " + row.var_5193.index);
         }
         catch(e:Error)
         {
         }
         return true;
      }

      public static function applyRow(core:Object, index:int, direction:int, senderId:uint) : void
      {
         if(index == CONTROL_ROW)
         {
            applyControl(core,direction,senderId);
            return;
         }
         var screen:Object = ScreenManager.screenTrainingMenu;
         var value:Object = class_571[String(class_571.__constructs__[index])];
         if(value == null)
         {
            return;
         }
         var row:Object = screen.var_3096 != null ? screen.var_3096.method_5042(value) : null;
         if(row == null)
         {
            row = new class_704();
            row.var_5193 = value;
         }
         var local:Object = core.mClientEnt;
         var players:Object = core.mEntities;
         for(var i:int = 0; i < int(players.length); i++)
         {
            if(players[i] != null && uint(players[i].var_14924) == senderId && players[i].mBrain == null)
            {
               core.mClientEnt = players[i];
            }
         }
         applying = true;
         try
         {
            screen.method_2960(row,direction);
            screen.ForceUpdate();
         }
         finally
         {
            applying = false;
            core.mClientEnt = local;
         }
      }

      public static function menuOpened(screen:Object) : void
      {
         if(!active || screen.owner.mClientEnt != null)
         {
            return;
         }
         try
         {
            var core:Object = screen.owner;
            var players:Object = core.mEntities;
            for(var i:int = 0; i < int(players.length); i++)
            {
               var p:Object = players[i];
               if(p != null && p.mBrain == null && uint(p.var_14924) == uint(core.var_14924) && p.mHeroType != null)
               {
                  screen.var_1117 = int(HeroType.var_10844.indexOf(p.mHeroType));
                  screen.var_3018 = int(p.mHeroType.mCostumes.indexOf(p.mCostumeType));
                  if(p.mCostumeType != null && p.mCostumeType.var_9323 && p.var_10958 != null)
                  {
                     screen.var_3018 = int(p.mHeroType.mCostumes.indexOf(p.var_10958[0]));
                  }
                  screen.var_15184 = ColorSchemeType.gColorSchemeById.indexOf(p.mColorScheme);
                  screen.var_4174 = screen.var_1117;
                  screen.var_6884 = screen.var_3018;
                  screen.var_9145 = screen.var_15184;
                  screen.ForceUpdate();
                  return;
               }
            }
         }
         catch(e:*)
         {
            ErrorLog.write("online training menu: " + e);
         }
      }

      public static function closing(screen:Object) : void
      {
         if(!active || applyingLook)
         {
            return;
         }
         try
         {
            var flags:uint = 0;
            var look:Array = [0];
            for(var i:int = 0; i < LOOK_FIELDS.length; i++)
            {
               var f:Array = LOOK_FIELDS[i];
               if(int(screen[f[0]]) != int(screen[f[1]]))
               {
                  flags |= 1 << i;
               }
               look.push((HERO_FIELDS.indexOf(i) >= 0 ? heroId(int(screen[f[1]])) : int(screen[f[1]])) & 0xFFFF);
               screen[f[0]] = screen[f[1]];
            }
            if(flags != 0 && TrainingSync.usable)
            {
               look[0] = flags;
               TrainingSync.queueLocal(screen.owner,TrainingSync.LOOK,0,look);
            }
            else if(flags != 0)
            {
               refuses("Training look " + flags);
            }
            if(int(screen.var_2972) != int(screen.var_1595))
            {
               if(TrainingSync.usable)
               {
                  TrainingSync.queueLocal(screen.owner,CONTROL_ROW,int(screen.var_2972));
               }
               else
               {
                  refuses("Training bot control " + screen.var_2972);
                  screen.var_2972 = screen.var_1595;
               }
               screen.var_1595 = screen.var_2972;
            }
         }
         catch(e:Error)
         {
            ErrorLog.write("online training closing: " + e + " " + e.getStackTrace());
         }
      }

      public static function applyLook(core:Object, look:Array, senderId:uint) : void
      {
         var screen:Object = ScreenManager.screenTrainingMenu;
         var flags:uint = uint(look[0]);
         var saved:Object = {};
         var i:int;
         for(i = 0; i < LOOK_FIELDS.length; i++)
         {
            saved[LOOK_FIELDS[i][0]] = screen[LOOK_FIELDS[i][0]];
            saved[LOOK_FIELDS[i][1]] = screen[LOOK_FIELDS[i][1]];
         }
         var savedMode:Object = screen.var_2428;
         var savedControl:int = int(screen.var_1595);
         var local:Object = core.mClientEnt;
         var loadouts:Object = core.mProfileManager.mProfileDatas;
         var sender:Object = null;
         var players:Object = core.mEntities;
         for(i = 0; i < int(players.length); i++)
         {
            if(players[i] != null && uint(players[i].var_14924) == senderId && players[i].mBrain == null)
            {
               sender = players[i];
            }
         }
         applyingLook = true;
         var failed:* = null;
         try
         {
            core.mProfileManager.mProfileDatas = new StringMap();
            screen.var_2428 = screen.var_14251;
            screen.var_1595 = screen.var_2972;
            for(var part:int = 0; part < 2; part++)
            {
               var from:int = part == 0 ? 0 : 3;
               var to:int = part == 0 ? 3 : 5;
               var any:Boolean = false;
               for(i = 0; i < LOOK_FIELDS.length; i++)
               {
                  var value:int = lookValue(look,i);
                  var changed:Boolean = i >= from && i < to && (flags & (1 << i)) != 0;
                  screen[LOOK_FIELDS[i][1]] = value;
                  screen[LOOK_FIELDS[i][0]] = changed ? -2 : value;
                  any = any || changed;
               }
               if(any && (part == 1 || sender != null))
               {
                  core.mClientEnt = part == 0 ? sender : local;
                  screen.method_8833();
               }
            }
         }
         catch(e:*)
         {
            failed = e;
         }
         applyingLook = false;
         core.mClientEnt = local;
         core.mProfileManager.mProfileDatas = loadouts;
         screen.var_2428 = savedMode;
         screen.var_1595 = savedControl;
         var mine:Boolean = local != null && uint(local.var_14924) == senderId;
         for(i = 0; i < LOOK_FIELDS.length; i++)
         {
            var af:String = LOOK_FIELDS[i][0];
            var mf:String = LOOK_FIELDS[i][1];
            screen[af] = saved[af];
            screen[mf] = saved[mf];
            if((flags & (1 << i)) != 0 && (i >= 3 || mine) && int(saved[af]) == int(saved[mf]))
            {
               screen[af] = screen[mf] = lookValue(look,i);
            }
         }
         if(failed != null)
         {
            throw failed;
         }
      }

      public static function applyControl(core:Object, mode:int, senderId:uint) : void
      {
         var screen:Object = ScreenManager.screenTrainingMenu;
         var sender:Object = null;
         var previous:Object = null;
         var players:Object = core.mEntities;
         for(var i:int = 0; i < int(players.length); i++)
         {
            var p:Object = players[i];
            if(p != null && p.mBrain == null && uint(p.var_14924) == senderId)
            {
               sender = p;
            }
            if(p != null && p.mBrain == null && controlledBy != 0 && uint(p.var_14924) == controlledBy)
            {
               previous = p;
            }
         }
         if(sender == null || mode < 0 || mode > 3)
         {
            return;
         }
         var mine:Boolean = int(screen.var_2972) != int(screen.var_1595);
         var menuValue:int = int(screen.var_2972);
         if(previous != null)
         {
            previous.mbDoNotSendInputs = false;
         }
         var local:Object = core.mClientEnt;
         core.mClientEnt = sender;
         screen.var_2972 = mode;
         var failed:* = null;
         try
         {
            screen.method_5626();
         }
         catch(e:*)
         {
            failed = e;
         }
         core.mClientEnt = local;
         controlledBy = mode == 0 ? 0 : senderId;
         P2PSession.botController = controlledBy;
         screen.var_1595 = mode;
         screen.var_2972 = mine ? menuValue : mode;
         try
         {
            screen.ForceUpdate();
         }
         catch(e2:*)
         {
         }
         Platform.log("online training: bot control " + mode + " from ID " + senderId);
         if(failed != null)
         {
            throw failed;
         }
      }

      public static function refusesKey(core:Object, key:String, held:uint = 0) : Boolean
      {
         if(active && (key == "F7" || key == "F6" || key == "F5") && TrainingSync.usable)
         {
            TrainingSync.pauseKey(core,key,held);
            return true;
         }
         return refuses("Training key " + key);
      }

      public static function menuPaused(screen:Object) : void
      {
         if(!active)
         {
            return;
         }
         screen.owner.EndStatePause();
      }
   }
}
