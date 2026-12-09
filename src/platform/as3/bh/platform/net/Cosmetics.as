package bh.platform.net
{
   import bh.platform.Hooks;

   public final class Cosmetics
   {
      public static const PACKET:int = 11018;

      private static const FIELDS:Array = ["mAvatar","var_11357","mPlayerThemeID","mTrailEffectID","mWinTaunt","mLoseTaunt","var_6171"];

      private static const TABLES:Array = ["avatarTypes","SeasonBorderTypes","PlayerThemeTypes","TrailEffectTypes","TauntTypes",
         "TauntTypes","MonikerTypes"];

      private static const ROOM:int = 2445;

      private static var known:Object = {};

      private static var registered:Boolean = false;

      private static var rolledFrom:String = null;

      private static var rolled:Array = null;

      public function Cosmetics()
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
         Hooks.matchEnded.add(function(state:uint):void
         {
            rolledFrom = null;
         });
      }

      public static function mine() : Array
      {
         var core:Object = Object(GameApp.mainInstance).game;
         var inv:Object = core.mUnlockManager;
         var from:String = picksOf(inv);
         if(rolled != null && from == rolledFrom)
         {
            return rolled.concat();
         }
         var l:PlayerData = new PlayerData();
         inv.FillPlayerData(l);
         var out:Array = [];
         for each(var f:String in FIELDS)
         {
            out.push(uint(l[f]));
         }
         for(var i:int = 0; i < 8; i++)
         {
            out.push(uint(l.mTaunt0[i]));
         }
         out.push(uint(inv.method_7527()));
         rolledFrom = from;
         rolled = out;
         return out.concat();
      }

      private static function picksOf(inv:Object) : String
      {
         var from:String = uint(inv.mEquippedAvatar) + "," + uint(inv.var_15373) + ";";
         for each(var set:Object in [inv.var_6723,inv.var_9251,inv.var_14137,inv.var_3339,inv.var_4570,inv.var_5263])
         {
            for each(var w:* in set.var_3879)
            {
               from += uint(w) + ",";
            }
            from += ";";
         }
         for each(var emote:* in inv.mEquippedTaunts)
         {
            from += uint(emote) + ",";
         }
         return from;
      }

      private static function defaults() : Array
      {
         var out:Array = [uint(AvatarType.DEFAULT_AVATAR.mAvatarID),uint(class_581.var_12742.var_6554),
            uint(PlayerThemeType.DEFAULT_THEME.mPlayerThemeID),uint(TrailEffectType.DEFAULT_TRAIL.mDataID),uint(TauntType.TAUNT_DEFAULT.mTauntID),
            uint(TauntType.TAUNT_DEFAULT_DEFEAT.mTauntID),0];
         for(var i:int = 0; i < 8; i++)
         {
            out.push(0);
         }
         return out;
      }

      public static function sendMine() : void
      {
         try
         {
            var values:Array = mine();
            var core:Object = Object(GameApp.mainInstance).game;
            var packet:NetPacket = new NetPacket(PACKET);
            packet.writeUint(uint(values.length));
            for each(var v:uint in values)
            {
               packet.writeUint(v);
            }
            core.sendToServer(packet);
            packet.DestroyPacket();
         }
         catch(e:Error)
         {
            PrivateServer.log("cosmetics: could not send ours (" + e.message + ")");
         }
      }

      public static function filled(member:Object, loadout:Object) : void
      {
         try
         {
            var core:Object = Object(GameApp.mainInstance).game;
            var id:uint = uint(member.var_14924);
            if(id == uint(core.var_14924) || !P2PSession.active)
            {
               return;
            }
            var v:Array = known[id];
            if(v == null)
            {
               v = defaults();
               PrivateServer.log("cosmetics: none from player " + id + "; the game's defaults");
            }
            for(var i:int = 0; i < FIELDS.length && i < v.length; i++)
            {
               loadout[FIELDS[i]] = TABLES[i] != null ? ModItems.id(TABLES[i],id,uint(v[i])) : uint(v[i]);
            }
            for(var j:int = 0; j < 8 && FIELDS.length + j < v.length; j++)
            {
               loadout.mTaunt0[j] = ModItems.id("TauntTypes",id,uint(v[FIELDS.length + j]));
            }
         }
         catch(e:Error)
         {
            PrivateServer.log("cosmetics: could not apply player " + member.var_14924 + "'s (" + e.message + ")");
         }
      }

      private static function onPacket(packet:Object) : Boolean
      {
         if(packet == null)
         {
            return false;
         }
         if(packet.type == ROOM || packet.type == P2PMatch.MATCH_FOUND)
         {
            if(packet.type == P2PMatch.MATCH_FOUND)
            {
               rolledFrom = null;
            }
            sendMine();
            return false;
         }
         if(packet.type != PACKET)
         {
            return false;
         }
         try
         {
            var id:uint = packet.readUint();
            var n:uint = Math.min(64,packet.readUint());
            var v:Array = [];
            for(var i:uint = 0; i < n; i++)
            {
               v.push(packet.readUint());
            }
            known[id] = v;
         }
         catch(e:Error)
         {
            PrivateServer.log("cosmetics: bad 11018 (" + e.message + ")");
         }
         return true;
      }
   }
}
