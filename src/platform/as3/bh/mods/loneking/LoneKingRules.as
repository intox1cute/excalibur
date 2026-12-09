package bh.mods.loneking
{
   import bh.platform.Platform;

   public class LoneKingRules extends class_347
   {
      private var contested:uint = 0;

      private var held:uint = 0;

      public function LoneKingRules(game:GameCore)
      {
         super(game);
      }

      override public function method_454(param1:uint) : void
      {
         var hill:int = var_7595;
         var scoring:Boolean = hill >= 0 && param1 % 400 == 0 && param1 < uint(var_6386 + var_13330);
         var teams:int = scoring ? teamsOnHill(hill) : 0;
         if(teams < 2)
         {
            if(teams == 1)
            {
               held++;
            }
            super.method_454(param1);
            return;
         }
         contested++;
         var_7595 = -1;
         super.method_454(param1);
         var_7595 = hill;
         var blue:Array = owner.mRulesManager.var_5325;
         var red:Array = owner.mRulesManager.var_13378;
         for(var i:int = 0; i < blue.length; i++)
         {
            blue[i].isActive = i != hill;
            red[i].isActive = i == hill;
         }
      }

      private function teamsOnHill(hill:int) : int
      {
         var seen:Object = {};
         var count:int = 0;
         var byTeam:Boolean = (owner.mGameSettings.mFlags & 1) != 0;
         for each(var legend:Entity in owner.mEntities)
         {
            if(legend.mEntState == 5 || legend.mEntState == 4 || legend.mEntState == 3 || legend.mbStunned())
            {
               continue;
            }
            var x:Number = legend.var_6320.GetFloat(legend.mPhysPosX_index);
            var y:Number = legend.var_6320.GetFloat(legend.mPhysPosY_index);
            for each(var volume:Volume in var_11743)
            {
               if(volume.mIgnoreOnTeam == hill && volume.PointInside(x,y))
               {
                  var key:uint = byTeam ? legend.mTeam : legend.mEntID;
                  if(!seen[key])
                  {
                     seen[key] = true;
                     count++;
                  }
                  break;
               }
            }
         }
         return count;
      }

      override public function method_1924() : void
      {
         Platform.log("lone king: " + held + " scoring steps held alone, " + contested + " contested (no points)");
         contested = 0;
         held = 0;
         super.method_1924();
      }
   }
}
