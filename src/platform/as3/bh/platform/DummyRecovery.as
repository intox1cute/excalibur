package bh.platform
{
   import bh.platform.net.RemoteInput;

   public final class DummyRecovery
   {
      public static const KEY:uint = 115;
      private static const TRAINING_MODE:uint = 32768;
      private static const RECOVERY_STATE:String = "HardRecovery";
      private static const CHOSEN:uint = 8;
      private static const JUMPS:uint = 8;
      public static const LATE_DROP:Number = 150;
      public static const NAMES:Array = ["Game","Full","Late","None","Random"];
      private static const FULL:uint = 1;
      private static const LATE:uint = 2;
      private static const NONE:uint = 3;
      private static const RANDOM:uint = 4;

      private static var brain:Object = null;
      private static var level:uint = 0;
      private static var kinds:uint = 0;
      private static var episode:uint = 0;
      private static var waiting:Boolean = false;
      private static var startedAt:uint = 0;
      private static var knockedOut:Boolean = false;
      public static var episodes:uint = 0;
      public static var lastEnd:String = "";

      public function DummyRecovery()
      {
      }

      public static function init() : void
      {
         Hooks.keyDown.add(onKey);
         Hooks.simulationFrame.add(onFrame);
         Hooks.inputSampling.add(onSampling);
         Hooks.matchStarted.add(function():void
         {
            brain = null;
            waiting = false;
            episodes = 0;
         });
      }

      public static function get mode() : uint
      {
         var v:uint = uint(ModSettings.value("dummyRecovery"));
         return v < NAMES.length ? v : 0;
      }

      public static function set mode(v:uint) : void
      {
         ModSettings.setValue("dummyRecovery",v % NAMES.length);
         Platform.log("dummy recovery " + NAMES[mode]);
         DummyDrift.show("Dummy recovery: " + NAMES[mode] + "  (Shift+F4)");
      }

      private static function game() : Object
      {
         try
         {
            return ScreenManager.owner;
         }
         catch(e:Error)
         {
         }
         return null;
      }

      private static function onKey(event:Object) : Boolean
      {
         if(event == null || !event.shiftKey || event.ctrlKey || event.altKey || uint(event.keyCode) != KEY)
         {
            return false;
         }
         var core:Object = game();
         if(!Platform.matchRunning || core == null || (uint(core.mGameState) & TRAINING_MODE) == 0 || OnlineTraining.active)
         {
            return false;
         }
         mode = mode + 1;
         return true;
      }

      private static function dummyBrain(core:Object) : Object
      {
         if(core == null || (uint(core.mGameState) & TRAINING_MODE) == 0 || OnlineTraining.active)
         {
            return null;
         }
         var players:Object = core.mEntities;
         if(int(players.length) < 2 || players[1] == null)
         {
            return null;
         }
         var b:Object = players[1].mBrain;
         return b != null && b.mbUseTrainerState ? b : null;
      }

      private static function recovering(b:Object) : Boolean
      {
         return b != null && b.mCurrState != null && b.mCurrState.stateName == RECOVERY_STATE;
      }

      public static function wantsBack(dummy:Object) : Boolean
      {
         return dummy != null && recovering(dummy.mBrain);
      }

      private static function onFrame(core:Object) : void
      {
         if(brain == null && mode == 0)
         {
            return;
         }
         var b:Object = dummyBrain(core);
         if(brain != null && (b != brain || !recovering(b)))
         {
            end(core);
         }
         if(brain == null && b != null && mode != 0 && recovering(b) && core.mEntities[1].mbAirborne())
         {
            start(core,b);
         }
         if(brain != null && uint(core.mEntities[1].mEntState) == 3)
         {
            knockedOut = true;
         }
         if(brain != null && waiting && episode == LATE)
         {
            var target:Object = brain.mCurrState.var_13012;
            var dummy:Object = core.mEntities[1];
            if(target != null && Number(dummy.get_mPhysPosY()) > Number(target.startY) + LATE_DROP)
            {
               waiting = false;
               setUp();
            }
         }
      }

      private static function start(core:Object, b:Object) : void
      {
         brain = b;
         level = uint(b.mDifficulty);
         kinds = uint(b.var_13275);
         episode = mode == RANDOM ? FULL + uint(Math.random() * 3) : mode;
         waiting = episode != FULL;
         startedAt = uint(core.mServerTimeLastTick);
         knockedOut = false;
         episodes++;
         if(episode == FULL)
         {
            setUp();
         }
      }

      private static function setUp() : void
      {
         brain.mDifficulty = CHOSEN;
         brain.var_13275 = kinds | JUMPS;
      }

      private static function end(core:Object) : void
      {
         if(uint(brain.mDifficulty) == CHOSEN)
         {
            brain.mDifficulty = level;
            brain.var_13275 = kinds;
         }
         var dummy:Object = core != null && core.mEntities.length > 1 ? core.mEntities[1] : null;
         lastEnd = NAMES[episode] + (knockedOut ? " KO, " : " ") + (dummy == null ? "gone" : (dummy.mbAirborne() ? "in the air" :
            "landed") + " state " + dummy.mEntState) + " +" + (uint(core.mServerTimeLastTick) - startedAt) + " ms";
         brain = null;
         waiting = false;
      }

      public static function loaded() : void
      {
         var core:Object = game();
         if(brain != null && core != null)
         {
            end(core);
            lastEnd += " (load)";
         }
      }

      private static function onSampling(state:Object, time:uint) : Boolean
      {
         if(brain == null || !waiting)
         {
            return false;
         }
         var core:Object = state.owner;
         if(core == null || int(core.mEntities.length) < 2 || core.mEntities[1].mPlayerInput !== state)
         {
            return false;
         }
         if(RemoteInput.bitsAt(state,time) != 0)
         {
            RemoteInput.feed(state,time,0);
         }
         return true;
      }

      public static function describe() : String
      {
         var core:Object = game();
         if(core == null || core.mEntities.length < 2)
         {
            return "no dummy";
         }
         var dummy:Object = core.mEntities[1];
         var b:Object = dummy.mBrain;
         var st:Object = b != null ? b.mCurrState : null;
         var s:String = Number(dummy.get_mPhysPosX()).toFixed(0) + "," + Number(dummy.get_mPhysPosY()).toFixed(0) + " " +
            (dummy.mbAirborne() ? "air" : "ground") + " s" + dummy.mEntState + (dummy.mbStunned() ? " stun" : "");
         if(st != null)
         {
            s += " " + st.stateName;
            if(st.stateName == RECOVERY_STATE)
            {
               s += " phase " + st.var_771 + (st.var_13012 != null ? " ledge " + Number(st.var_13012.startX).toFixed(0) + "," +
                  Number(st.var_13012.startY).toFixed(0) + ".." + Number(st.var_13012.endX).toFixed(0) : "");
            }
         }
         if(b != null)
         {
            s += " level " + b.mDifficulty + " kinds " + b.var_13275 + " think " + b.mNextThinkTime + " react " + b.mPowerAction + "@" +
               b.var_3432 + " held " + b.var_442 + " wait " + b.var_5854 + " flag " + dummy.mbSuddenDeathFreeze;
         }
         return s + (brain != null ? " [" + NAMES[episode] + (waiting ? " waiting" : "") + "]" : "");
      }
   }
}
