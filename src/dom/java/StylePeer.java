//
// Copyright (c) 2017, Brian Frank and Andy Frank
// Licensed under the Academic Free License version 3.0
//
// History:
//   15 May 2017  Andy Frank  Creation
//

package fan.dom;

import java.util.ArrayList;
import java.util.HashMap;
import fan.sys.*;
import fanx.interop.*;

public class StylePeer
{

//////////////////////////////////////////////////////////////////////////
// Construction
//////////////////////////////////////////////////////////////////////////

  public static StylePeer make(Style fan)
  {
    return DomPeerFactory.factory().makeStyle(fan);
  }

//////////////////////////////////////////////////////////////////////////
// Methods
//////////////////////////////////////////////////////////////////////////

  public List classes(Style self) { return List.make(Sys.StrType, classList); }

  public boolean hasClass(Style self, String name)
  {
    return classList.contains(name);
  }

  // for Elem.setAttr("class", ...) support
  public void _setClass(Style self, String name)
  {
    classList.clear();
    doAddClass(name);
  }

  private void doAddClass(String name)
  {
    // for compatibility with js (pass multiple space separated classes)
    String[] list = name.split("\\s+");
    for (int i=0; i<list.length; i++)
    {
      String n = list[i];
      if (n.length() == 0) continue;
      if (!classList.contains(n)) classList.add(n);
    }
  }

  public Style addClass(Style self, String name)
  {
    String old = classAttr();
    doAddClass(name);
    classChanged(old);
    return self;
  }

  public Style removeClass(Style self, String name)
  {
    String old = classAttr();
    int i = classList.indexOf(name);
    if (i >= 0) classList.remove(i);
    classChanged(old);
    return self;
  }

  // Get the class attribute value for mutation records, or null if
  // nobody is observing or there are no classes
  private String classAttr()
  {
    return !MutationObserverPeer.isActive() || classList.size() == 0 ? null : String.join(" ", classList);
  }

  private void classChanged(String old)
  {
    if (elem == null || !MutationObserverPeer.isActive()) return;
    String cur = classAttr();
    if (cur == null ? old != null : !cur.equals(old)) MutationObserverPeer.attr(elem, "class", old);
  }

  // Clear the inline styles
  public Style clear(Style self) { props.clear(); return self; }

  // There are no stylesheets and no layout on the JVM, so the
  // computed style is just the inline style
  public Object computed(Style self, String name) { return props.get(name); }

  public Object effective(Style self, String name) { return props.get(name); }

  // A property which is not set is the empty string, as it is in a
  // browser
  public Object get(Style self, String name)
  {
    Object val = props.get(name);
    return val == null ? "" : val;
  }

  public void setProp(Style self, String name, String val)
  {
    if (val == null) props.remove(name);
    else props.put(name, val);
  }


//////////////////////////////////////////////////////////////////////////
// Fields
//////////////////////////////////////////////////////////////////////////

  Elem elem;   // element this is the style of
  private ArrayList<String> classList = new ArrayList<String>();
  HashMap props = new HashMap();
}