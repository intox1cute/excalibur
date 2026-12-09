package bh.platform.net
{
   public final class RemoteInput
   {
      public function RemoteInput()
      {
      }

      public static function feed(state:Object, time:uint, bits:uint) : void
      {
         var history:Array = state.mConfirmedInputs;
         var last:Object = history.length > 0 ? history[history.length - 1] : null;
         if(last != null && last.mInputTime == time)
         {
            last.mInputData = bits;
         }
         else if(last != null && last.mInputTime > time)
         {
            state.InsertInConfirmedInOrder(new InputState(time,bits));
         }
         else
         {
            history.push(new InputState(time,bits));
         }
      }

      public static function bitsAt(state:Object, time:uint) : uint
      {
         var history:Array = state.mConfirmedInputs;
         for(var i:int = history.length - 1; i >= 0; i--)
         {
            if(history[i].mInputTime <= time)
            {
               return history[i].mInputData;
            }
         }
         return 0;
      }
   }
}
