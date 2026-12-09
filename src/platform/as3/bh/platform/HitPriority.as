package bh.platform
{
   public class HitPriority
   {
      private static var known:Boolean = false;
      private static var original:Boolean = false;

      private static var kept:uint = 0;

      private static var seen:Boolean = false;

      public function HitPriority()
      {
         super();
      }

      public static function related(a:Object, b:Object) : Boolean
      {
         if(!known)
         {
            known = true;
            original = ModSettings.flag("carryHitsEverywhere",false);
         }
         if(original)
         {
            return true;
         }
         if(!seen && (a.powerType.var_9110 || b.powerType.var_9110))
         {
            seen = true;
            Platform.log("carry hit priority: a carry signature's hit met another hit in the same step");
         }
         var at:uint = uint(a.targetEntID);
         var aa:uint = uint(a.sourceEntID);
         var bt:uint = uint(b.targetEntID);
         var ba:uint = uint(b.sourceEntID);
         if(at == bt || at == ba || aa == bt || aa == ba)
         {
            return true;
         }
         if(Boolean(a.powerType.var_9110) != Boolean(b.powerType.var_9110))
         {
            kept++;
            if(kept <= 5 || kept % 100 == 0)
            {
               Platform.log("carry hit priority " + kept + ": a hit between other players kept (the game cancelled it)");
            }
         }
         return false;
      }
   }
}
