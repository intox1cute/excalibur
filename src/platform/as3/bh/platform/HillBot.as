package bh.platform
{
   import flash.geom.Point;

   public class HillBot extends CTFState
   {
      public function HillBot(param1:Entity, param2:String = undefined)
      {
         if(param2 == null)
         {
            param2 = "HillState";
         }
         super(param1,param2);
      }

      public static function pick(brain:Brain, picked:Class) : Class
      {
         if(brain.owner == null || !(brain.owner.mRulesManager.var_1745 is class_347) || !ModSettings.flag("hillBots",true))
         {
            return picked;
         }
         if(brain.mCurrState is HillBot)
         {
            return picked == MeleeState || picked == class_191 ? picked : null;
         }
         if(brain.mCurrState is class_191 && picked == null)
         {
            return null;
         }
         var target:Entity = brain.mTarget;
         if(target != null && target.mEntState != 3 && target.mEntState != 4 && target.mEntState != 5 && hillCentre(brain.owner,spot))
         {
            var dx:Number = target.var_6320.GetFloat(target.mPhysPosX_index) - spot.x;
            var dy:Number = target.var_6320.GetFloat(target.mPhysPosY_index) - spot.y;
            if(dx * dx + dy * dy < FIGHT_RANGE * FIGHT_RANGE)
            {
               return picked;
            }
         }
         return HillBot;
      }

      public static const FIGHT_RANGE:Number = 600;

      public static const STAND:Number = 45;

      private static var spot:Point = new Point();

      public static function hillCentre(game:GameCore, p:Point) : Boolean
      {
         var rules:class_347 = game.mRulesManager.var_1745 as class_347;
         if(rules == null || rules.var_11743 == null)
         {
            return false;
         }
         for each(var volume:Volume in rules.var_11743)
         {
            if(volume.mIgnoreOnTeam == rules.var_7595)
            {
               p.x = (volume.tlX + volume.brX) / 2;
               p.y = Math.max(volume.brY,volume.tlY) - STAND;
               return true;
            }
         }
         return false;
      }

      override public function method_8992() : void
      {
         var_10336 = 1;
      }

      override public function method_3667(param1:Point) : void
      {
         hillCentre(owner,param1);
      }
   }
}
