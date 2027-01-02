import * as icons from "@phosphor-icons/react";
import type { Icon, IconProps } from "@phosphor-icons/react";
import { rtl } from "@/lib/language";

/** Une icône qui montre un côté suit le sens de la lecture : en arabe, « revenir » pointe vers la droite. */
const directed = (Drawn: Icon) =>
  function Directed(props: IconProps) {
    return <Drawn mirrored={rtl()} {...props} />;
  };

export const ArrowBendUpRight = directed(icons.ArrowBendUpRight);
export const ArrowLeft = directed(icons.ArrowLeft);
export const ArrowSquareOut = directed(icons.ArrowSquareOut);
export const ArrowUpRight = directed(icons.ArrowUpRight);
export const ArrowUUpLeft = directed(icons.ArrowUUpLeft);
export const CaretLeft = directed(icons.CaretLeft);
export const CaretRight = directed(icons.CaretRight);
export const SidebarSimple = directed(icons.SidebarSimple);
export const SignIn = directed(icons.SignIn);
