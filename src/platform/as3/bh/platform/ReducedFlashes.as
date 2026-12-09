package bh.platform
{
   public final class ReducedFlashes
   {
      private static const RESPAWN_OFFSET:uint = 0x444444;

      private static var steady:Boolean = false;

      public static const KO_LEVELS:Array = [100,50,25];
      private static var koPercent:int = 100;
      public static var koEffects:int = 0;

      public static var respawnSteps:int = 0;
      public static var timedSteps:int = 0;

      public static function init() : void
      {
         steady = ModSettings.flag("steadyBlinks",false);
         var v:* = ModSettings.value("koEffects");
         koPercent = v is Number && KO_LEVELS.indexOf(int(v)) >= 0 ? int(v) : 100;
         Hooks.legendTinted.add(tinted);
      }

      public static function get on() : Boolean
      {
         return steady;
      }

      public static function set on(v:Boolean) : void
      {
         steady = v;
         ModSettings.setFlag("steadyBlinks",v);
      }

      public static function get koStrength() : int
      {
         return koPercent;
      }

      public static function set koStrength(p:int) : void
      {
         koPercent = KO_LEVELS.indexOf(p) >= 0 ? p : 100;
         ModSettings.setValue("koEffects",koPercent);
      }

      public static function koEffect(effect:SuperAnimInstance) : void
      {
         koEffects++;
         if(koPercent == 100 || effect == null || effect.mTheDO3D == null)
         {
            return;
         }
         effect.mTheDO3D.mAlpha = koPercent / 100;
      }

      private static function tinted(legend:Entity, time:uint) : void
      {
         if(!steady || legend.mGfx == null)
         {
            return;
         }
         var game:GameCore = legend.owner;
         if(game.mGameSettings != null && game.mGameSettings.mScoringType == ScoringType.VOLLEY_BATTLE)
         {
            return;
         }
         if(cooldownMarksShown(game))
         {
            return;
         }
         if(legend.mEntState == 5 || (legend.mEntFlags & Entity.var_2436) != 0)
         {
            legend.mGfx.ApplyTemporaryTint(0xFFFFFF,RESPAWN_OFFSET);
            respawnSteps++;
         }
         else if((legend.mEntFlags & Entity.var_10465) != 0 && legend.mW4O65BcLastPhysPosY_offset != 0 && uint(legend.mW4O65BcLastPhysPosY_offset - time) < 1000 &&
            !legend.HasDodgeInvulnerability(time) && !legend.method_3422() && !(legend.mStunTimeStamp != 0 && uint(legend.mStunTimeStamp + 175) >= time))
         {
            legend.mGfx.ApplyTemporaryTint(0xBBBBBB,0x444444);
            timedSteps++;
         }
      }

      private static function cooldownMarksShown(game:GameCore) : Boolean
      {
         var training:ScreenTrainingMenu = ScreenManager.screenTrainingMenu;
         if(training == null || !training.var_15138)
         {
            return false;
         }
         var flags:uint = game.mGameState;
         var shared:Boolean = (flags & 32) != 0;
         if((flags & 32768) != 0 || shared && (game.mGameStateBeforePause & 32768) != 0)
         {
            return true;
         }
         return game.var_11424 == 2 && ((flags & 16) != 0 || shared && (game.mGameStateBeforePause & 16) != 0);
      }
   }
}
