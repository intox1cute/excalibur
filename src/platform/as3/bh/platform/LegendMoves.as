package bh.platform
{
   public final class LegendMoves
   {
      public static const SLOTS:Object = {"Combo1":1,"Forward":2,"Down":3,"Aerial":4,"Aerial_Forward":5,"Aerial_Down":6,"Smash_Forward":7,"Smash_Down":8,"Smash_Aerial_Up":9,"Smash_Aerial_Down":10,"Smash_Neutral":11};

      public static const EVERY:String = "*";

      private static const NAME:RegExp = /^[A-Za-z0-9_]+$/;

      private static var moves:Object = {};

      private static var slots:Object = {};

      private static var owners:Object = {};

      private static var missing:Object = {};

      private static var on:Object = {};

      private static var active:Boolean = false;

      private static var hooked:Boolean = false;

      public function LegendMoves()
      {
      }

      public static function clear() : void
      {
         moves = {};
         slots = {};
         owners = {};
         missing = {};
         on = {};
         active = false;
      }

      public static function slotOf(name:String) : int
      {
         if(name == null)
         {
            return 0;
         }
         if(name.indexOf("PowerType_") == 0)
         {
            name = name.substr(10);
         }
         return SLOTS.hasOwnProperty(name) ? int(SLOTS[name]) : 0;
      }

      public static function names() : Array
      {
         var out:Array = [];
         for(var name:String in SLOTS)
         {
            out.push(name);
         }
         return out.sort(function(a:String, b:String):int
         {
            return int(SLOTS[a]) - int(SLOTS[b]);
         });
      }

      public static function problem(spec:*) : String
      {
         if(spec == null || typeof spec != "object" || spec is Array)
         {
            return "\"legendMoves\" is not an object of legend -> weapon -> move slot -> power";
         }
         for(var hero:String in spec)
         {
            var weapons:* = spec[hero];
            if(hero != EVERY && !NAME.test(hero) || weapons == null || typeof weapons != "object" || weapons is Array)
            {
               return "\"legendMoves\" holds " + hero + ", not a legend name (or \"*\" for every legend) with an object of weapons";
            }
            for(var item:String in weapons)
            {
               var list:* = weapons[item];
               if(!NAME.test(item) || list == null || typeof list != "object" || list is Array)
               {
                  return "\"legendMoves\" holds " + hero + "/" + item + ", not a weapon name with an object of move slots";
               }
               for(var slot:String in list)
               {
                  if(slotOf(slot) == 0)
                  {
                     return "\"legendMoves\" holds " + hero + "/" + item + "/" + slot + ", not a move slot (" + names().join(", ") + ")";
                  }
                  if(!(list[slot] is String) || !NAME.test(list[slot]))
                  {
                     return "\"legendMoves\" holds " + hero + "/" + item + "/" + slot + " -> " + list[slot] + ", not a power name";
                  }
               }
            }
         }
         return null;
      }

      public static function add(mod:Object, report:Array) : int
      {
         var spec:* = mod != null ? mod.legendMoves : null;
         if(spec == null || problem(spec) != null)
         {
            return 0;
         }
         var n:int = 0;
         for(var hero:String in spec)
         {
            for(var item:String in spec[hero])
            {
               for(var slotName:String in spec[hero][item])
               {
                  var slot:int = slotOf(slotName);
                  var power:String = String(spec[hero][item][slotName]);
                  var key:String = hero + "\n" + item + "\n" + slot;
                  if(owners[key] != null && owners[key] != mod.id && report != null)
                  {
                     report.push("conflict legend move " + hero + "/" + item + "/" + slotName + ": " + owners[key] + " is overridden by " + mod.id);
                  }
                  moves[key] = power;
                  slots[hero + "\n" + item + "\n" + power] = slot;
                  owners[key] = mod.id;
                  n++;
               }
            }
         }
         if(!hooked)
         {
            hooked = true;
            Hooks.matchStarted.add(refresh);
         }
         return n;
      }

      public static function refresh() : void
      {
         on = {};
         active = false;
         for(var key:String in owners)
         {
            if(ContentMods.movesOn(owners[key]))
            {
               on[owners[key]] = true;
               active = true;
            }
         }
      }

      public static function isOn(id:String) : Boolean
      {
         return on[id] === true;
      }

      private static function find(hero:HeroType, item:ItemType, slot:uint) : String
      {
         var key:String = hero.mHeroName + "\n" + item.mItemName + "\n" + slot;
         if(moves[key] != null && on[owners[key]])
         {
            return key;
         }
         key = EVERY + "\n" + item.mItemName + "\n" + slot;
         return moves[key] != null && on[owners[key]] ? key : null;
      }

      private static function usable(key:String) : Boolean
      {
         if(PowerType.GetPowerByName(moves[key]) != null)
         {
            return true;
         }
         if(missing[key] == null)
         {
            missing[key] = true;
            ContentMods.report.push("legend move " + key.split("\n").join("/") + " of " + owners[key] + ": no power named " + moves[key] +
               ", the weapon's own move is used");
            ContentMods.writeReport();
         }
         return false;
      }

      public static function power(hero:HeroType, item:ItemType, slot:uint, name:String, state:Object = null) : String
      {
         if(!active || hero == null || item == null || slot < 1 || slot > 11)
         {
            return name;
         }
         var key:String = find(hero,item,slot);
         if(key == null || !usable(key))
         {
            return name;
         }
         return moves[key];
      }

      public static function slotFor(hero:HeroType, item:ItemType, name:String) : int
      {
         if(!active || hero == null || item == null || name == null)
         {
            return 0;
         }
         var key:String = hero.mHeroName + "\n" + item.mItemName + "\n" + name;
         if(slots[key] == null)
         {
            key = EVERY + "\n" + item.mItemName + "\n" + name;
         }
         if(slots[key] == null)
         {
            return 0;
         }
         var parts:Array = key.split("\n");
         return on[owners[parts[0] + "\n" + parts[1] + "\n" + slots[key]]] ? int(slots[key]) : 0;
      }
   }
}
