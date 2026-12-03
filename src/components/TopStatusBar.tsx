import { useCallback, useEffect, useRef, useState } from 'react';
import { Wifi, BatteryFull, BatteryMedium, BatteryLow, BatteryCharging, Zap } from 'lucide-react';
import type { AdaptivePalette, FocusZone, GameItem, SkylineConfig, UserProfile } from '../types/skyline';
import type { Switch2LayoutMetrics } from '../utils/rp5Layout';
import { vibrateSoftToggle } from '../utils/haptics';
import { UiKitAvatar } from './UiKitAvatar';

interface BatteryManagerLike extends EventTarget {
  level: number;
  charging: boolean;
}

interface TopStatusBarProps {
  metrics: Switch2LayoutMetrics;
  palette: AdaptivePalette;
  config: SkylineConfig;
  activeUser: UserProfile;
  activeGame: GameItem | null;
  focusZone: FocusZone;
  batteryRevealSignal?: number;
  hideStatusCluster?: boolean;
  onProfileClick: () => void;
  onStatusClick: () => void;
}

export function formatStatusClock(date: Date, format: '12hr' | '24hr'): string {
  const hours = date.getHours();
  const minutes = date.getMinutes().toString().padStart(2, '0');
  if (format === '24hr') {
    return `${hours.toString().padStart(2, '0')}:${minutes}`;
  }
  const period = hours >= 12 ? 'PM' : 'AM';
  const h12 = hours % 12 === 0 ? 12 : hours % 12;
  return `${h12}:${minutes} ${period}`;
}

export function useDeviceBatteryAndClock(
  timeFormat: '12hr' | '24hr',
  _showBatteryPercent: boolean,
  batteryRevealSignal = 0
) {
  const [clockText, setClockText] = useState(() => formatStatusClock(new Date(), timeFormat));
  const [batteryPct, setBatteryPct] = useState(86);
  const [isCharging, setIsCharging] = useState(false);
  const [batteryRevealed, setBatteryRevealed] = useState(true);
  const [isHourlyChime, setIsHourlyChime] = useState(false);
  const [isChargeEvent, setIsChargeEvent] = useState(true);
  const revealTimerRef = useRef<number | null>(null);
  const prevChargingRef = useRef<boolean | null>(null);
  const mountedRevealRef = useRef(false);
  const lastChimeHourRef = useRef<string>('');
  const prevLowBandRef = useRef<'ok' | 'low20' | 'crit10'>('ok');

  const triggerBatteryReveal = useCallback((opts?: { hourly?: boolean; chargeEvent?: boolean }) => {
    setBatteryRevealed(true);
    setIsHourlyChime(Boolean(opts?.hourly));
    setIsChargeEvent(Boolean(opts?.chargeEvent));
    if (revealTimerRef.current !== null) {
      window.clearTimeout(revealTimerRef.current);
    }
    revealTimerRef.current = window.setTimeout(() => {
      setBatteryRevealed(false);
      setIsHourlyChime(false);
      setIsChargeEvent(false);
      revealTimerRef.current = null;
    }, 5000);
  }, []);

  useEffect(() => {
    // Entering Home initially reveals battery percentage for 5 seconds, then hides unless kept on Home
    triggerBatteryReveal({ chargeEvent: true });
    return () => {
      if (revealTimerRef.current !== null) {
        window.clearTimeout(revealTimerRef.current);
        revealTimerRef.current = null;
      }
    };
  }, [triggerBatteryReveal]);

  useEffect(() => {
    if (!mountedRevealRef.current) {
      mountedRevealRef.current = true;
      return;
    }
    if (batteryRevealSignal > 0) {
      triggerBatteryReveal({ chargeEvent: true });
    }
  }, [batteryRevealSignal, triggerBatteryReveal]);

  useEffect(() => {
    let mounted = true;
    let batRef: BatteryManagerLike | null = null;

    const syncBattery = (bat: BatteryManagerLike) => {
      if (!mounted) return;
      const nextPct = Math.max(1, Math.min(100, Math.round((bat.level ?? 0.86) * 100)));
      const nextCharging = Boolean(bat.charging);
      const nextBand: 'ok' | 'low20' | 'crit10' = nextPct <= 10 ? 'crit10' : nextPct <= 20 ? 'low20' : 'ok';
      setBatteryPct(nextPct);
      if (prevChargingRef.current !== null && prevChargingRef.current !== nextCharging) {
        triggerBatteryReveal({ chargeEvent: true });
      } else if (prevLowBandRef.current !== nextBand && nextBand !== 'ok') {
        triggerBatteryReveal();
      }
      prevChargingRef.current = nextCharging;
      prevLowBandRef.current = nextBand;
      setIsCharging(nextCharging);
    };

    const onChargeChange = () => {
      if (batRef) syncBattery(batRef);
    };
    const onLevelChange = () => {
      if (batRef) syncBattery(batRef);
    };

    const nav = navigator as Navigator & { getBattery?: () => Promise<BatteryManagerLike> };
    if (typeof nav.getBattery === 'function') {
      nav
        .getBattery()
        .then((bat) => {
          if (!mounted) return;
          batRef = bat;
          prevChargingRef.current = Boolean(bat.charging);
          syncBattery(bat);
          bat.addEventListener('chargingchange', onChargeChange);
          bat.addEventListener('levelchange', onLevelChange);
        })
        .catch(() => {
          // Battery API unavailable
        });
    }

    return () => {
      mounted = false;
      if (batRef) {
        batRef.removeEventListener('chargingchange', onChargeChange);
        batRef.removeEventListener('levelchange', onLevelChange);
      }
    };
  }, [triggerBatteryReveal]);

  useEffect(() => {
    const checkClockAndHourly = () => {
      const now = new Date();
      setClockText(formatStatusClock(now, timeFormat));
      if (now.getMinutes() === 0) {
        const hourKey = `${now.getFullYear()}-${now.getMonth()}-${now.getDate()}-${now.getHours()}`;
        if (lastChimeHourRef.current !== hourKey) {
          lastChimeHourRef.current = hourKey;
          triggerBatteryReveal({ hourly: true });
        }
      }
    };
    checkClockAndHourly();
    const timer = window.setInterval(checkClockAndHourly, 5000);
    return () => window.clearInterval(timer);
  }, [timeFormat, triggerBatteryReveal]);

  const statusVisible = batteryRevealed && (batteryPct <= 20 || isHourlyChime || isChargeEvent);

  return {
    clockText,
    batteryPct,
    isCharging,
    batteryRevealed,
    isHourlyChime,
    statusVisible,
    triggerBatteryReveal,
  };
}

interface GlobalBatteryStatusOverlayProps {
  metrics: Switch2LayoutMetrics;
  palette: AdaptivePalette;
  config: SkylineConfig;
  clockText: string;
  batteryPct: number;
  isCharging: boolean;
  visible?: boolean;
  forceWhiteText?: boolean;
  onStatusClick?: () => void;
}

/**
 * Global Time + Battery + Wi-Fi overlay displayed at the exact Home top-right position
 * for 3 seconds ONLY when battery hits 20% or 10%, or at the top of every hour,
 * fading in and out with a soft frosted glass blur-to-clear transition.
 */
export function GlobalBatteryStatusOverlay({
  metrics,
  palette,
  config,
  clockText,
  batteryPct,
  isCharging,
  visible = false,
  forceWhiteText = false,
  onStatusClick,
}: GlobalBatteryStatusOverlayProps) {
  const isCriticalLow = batteryPct <= 10;
  const isLowAlert = batteryPct <= 20;

  const fontScale = (config.systemFontScalePct || 100) / 100;
  const iconH = Math.round(metrics.statusIconSize * 1.12);
  const statusTextSize = Math.round(iconH * fontScale);
  const pctSubSize = Math.max(10, Math.round(statusTextSize * 0.56));
  const inkText = isCriticalLow ? '#EF4444' : isLowAlert && !isCharging ? '#FACC15' : forceWhiteText ? '#FFFFFF' : palette.topBarText;
  const inkIcon = forceWhiteText ? '#FFFFFF' : palette.topBarIcon;
  const batteryColor = isCriticalLow
    ? '#EF4444'
    : isLowAlert
      ? '#FACC15'
      : isCharging
        ? '#34D399'
        : inkIcon;
  const BatteryGlyph = isCharging
    ? BatteryCharging
    : batteryPct >= 75
      ? BatteryFull
      : batteryPct >= 35
        ? BatteryMedium
        : BatteryLow;

  return (
    <div
      data-testid="global-charger-alert-overlay"
      aria-hidden={!visible}
      className="pointer-events-none absolute top-0 right-0 z-[95] flex items-center"
      style={{
        paddingRight: `${metrics.screenMargin}px`,
        paddingTop: `${metrics.topBarTopMargin}px`,
      }}
    >
      <div
        className={`flex items-center transition-all duration-700 ease-out will-change-[opacity,filter,transform] ${
          visible
            ? 'pointer-events-auto opacity-100 blur-0 scale-100'
            : 'pointer-events-none opacity-0 blur-md scale-95'
        }`}
        style={{
          minHeight: `${metrics.statusPillHeight}px`,
          gap: `${Math.max(12, Math.round(metrics.statusPillPaddingX * 0.72))}px`,
          textShadow: '0 2px 6px rgba(0, 0, 0, 0.92)',
        }}
      >
        <button
          type="button"
          onClick={onStatusClick}
          className="flex items-center cursor-pointer focus:outline-none border-0 bg-transparent"
          style={{ height: `${iconH}px` }}
        >
          <span
            className="font-ud-regular tabular-nums leading-none tracking-tight whitespace-nowrap"
            style={{ color: inkText, fontSize: `${statusTextSize}px` }}
          >
            {clockText}
          </span>
        </button>

        <div className="flex flex-row items-center gap-1.5 whitespace-nowrap" style={{ height: `${iconH}px` }}>
          <span
            className="inline-flex items-center justify-center gap-0.5 font-ud-regular tabular-nums leading-none"
            style={{ color: batteryColor, fontSize: `${Math.max(12, Math.round(statusTextSize * 0.78))}px` }}
          >
            {isCharging && <Zap className="w-3 h-3 fill-current shrink-0" />}
            <span>{batteryPct}%</span>
          </span>
          <BatteryGlyph
            aria-hidden="true"
            className="shrink-0"
            style={{
              width: `${Math.round(iconH * 1.1)}px`,
              height: `${iconH}px`,
              color: batteryColor,
            }}
            strokeWidth={2}
          />
        </div>

        {config.showWifi && (
          <div className="flex items-center" style={{ height: `${iconH}px` }}>
            <Wifi
              aria-hidden="true"
              style={{
                width: `${iconH}px`,
                height: `${iconH}px`,
                color: inkIcon,
              }}
              strokeWidth={2}
            />
          </div>
        )}
      </div>
    </div>
  );
}

export function TopStatusBar({
  metrics,
  palette,
  config,
  activeUser,
  focusZone,
  batteryRevealSignal = 0,
  hideStatusCluster = false,
  onProfileClick,
  onStatusClick,
}: TopStatusBarProps) {
  const {
    clockText,
    batteryPct,
    isCharging,
    statusVisible,
    triggerBatteryReveal,
  } = useDeviceBatteryAndClock(config.timeFormat, config.showBatteryPercent, batteryRevealSignal);

  const isProfileFocused = focusZone === 'profile';
  const BatteryGlyph = isCharging
    ? BatteryCharging
    : batteryPct >= 75
      ? BatteryFull
      : batteryPct >= 35
        ? BatteryMedium
        : BatteryLow;

  const fontScale = (config.systemFontScalePct || 100) / 100;
  const iconH = Math.round(metrics.statusIconSize * 1.12);
  const statusTextSize = Math.round(iconH * fontScale);
  const pctSubSize = Math.max(12, Math.round(statusTextSize * 0.78));
  const isCriticalLow = batteryPct <= 10;
  const isLowAlert = batteryPct <= 20;
  const batteryColor = isCharging
    ? '#34D399'
    : isCriticalLow
      ? '#EF4444'
      : isLowAlert
        ? '#FACC15'
        : palette.topBarText;
  const batteryIconColor = isCharging
    ? '#34D399'
    : isCriticalLow
      ? '#EF4444'
      : isLowAlert
        ? '#FACC15'
        : palette.topBarIcon;
  // On Home, time + battery icon + Wi-Fi always stay visible text-only (no bubble);
  // battery percentage sits horizontally to the LEFT of the battery icon, revealing for 5s on enter/charger toggle and only staying permanently on Home when configured.
  const percentVisible = !hideStatusCluster && (config.showBatteryPercent || statusVisible);

  return (
    <header
      className="relative z-30 flex items-center justify-between w-full shrink-0"
      style={{
        paddingLeft: `${metrics.screenMargin}px`,
        paddingRight: `${metrics.screenMargin}px`,
        paddingTop: `${metrics.topBarTopMargin}px`,
      }}
    >
      {/* Left: UI Kit Character Avatar & Enlarged Nickname matching status icon height */}
      <div className="flex items-center gap-3.5 min-w-0">
        <button
          type="button"
          data-testid="profile-button"
          onClick={onProfileClick}
          aria-label={`Switch user (${activeUser.name})`}
          className="relative rounded-full shrink-0 cursor-pointer focus:outline-none transition-transform duration-150 active:scale-95"
          style={{
            width: `${metrics.profileSize}px`,
            height: `${metrics.profileSize}px`,
          }}
        >
          <span
            aria-hidden="true"
            className={`absolute inset-0 rounded-full pointer-events-none transition-opacity duration-150 ${
              isProfileFocused ? 'opacity-100' : 'opacity-0'
            }`}
            style={{
              margin: `-${Math.max(4, Math.round(metrics.borderStroke * 0.65))}px`,
              border: `${Math.max(3, Math.round(metrics.borderStroke * 0.55))}px solid ${palette.dockRingColor}`,
            }}
          />
          <span
            className="block w-full h-full rounded-full overflow-hidden"
            style={{ backgroundColor: palette.cardSurface }}
          >
            <UiKitAvatar
              characterId={activeUser.characterId}
              size={metrics.profileSize}
              roundedClass="rounded-full"
              alt={activeUser.name}
            />
          </span>
        </button>

        <span
          data-testid="active-username"
          className="font-ud-regular leading-none truncate transition-colors duration-200"
          style={{
            color: palette.topBarText,
            fontSize: `${statusTextSize}px`,
          }}
        >
          {activeUser.name}
        </span>
      </div>

      {/* Right: Text & icons only (no bubble/pill); battery percentage sits to the LEFT of battery icon */}
      <div
        data-testid="status-pill"
        className="flex items-center bg-transparent"
        style={{
          minHeight: `${metrics.statusPillHeight}px`,
          gap: `${Math.max(12, Math.round(metrics.statusPillPaddingX * 0.72))}px`,
        }}
      >
        <button
          type="button"
          onClick={onStatusClick}
          aria-label="Open SkyLine 3 Theme Settings"
          className="flex items-center transition-opacity duration-150 cursor-pointer hover:opacity-80 active:scale-[0.98] focus:outline-none border-0 bg-transparent"
          style={{ height: `${iconH}px` }}
        >
          <span
            data-testid="status-time"
            className="font-ud-regular tabular-nums leading-none tracking-tight whitespace-nowrap transition-colors duration-200"
            style={{
              color: palette.topBarText,
              fontSize: `${statusTextSize}px`,
            }}
          >
            {clockText}
          </span>
        </button>

        <button
          type="button"
          onClick={() => {
            vibrateSoftToggle();
            triggerBatteryReveal({ chargeEvent: true });
          }}
          aria-label={`Battery ${batteryPct}%${isCharging ? ' Charging' : ''}`}
          className="flex flex-row items-center gap-1.5 whitespace-nowrap cursor-pointer focus:outline-none hover:opacity-85 transition-opacity border-0 bg-transparent"
          style={{ height: `${iconH}px` }}
          data-testid="status-battery"
        >
          <span
            data-testid="status-battery-pct"
            aria-hidden={!percentVisible}
            className={`inline-flex items-center justify-end gap-0.5 font-ud-regular tabular-nums leading-none overflow-hidden transition-all duration-500 ease-out will-change-[opacity,filter,transform,max-width] ${
              percentVisible
                ? 'opacity-100 blur-0 translate-x-0 scale-100 max-w-[84px]'
                : 'opacity-0 blur-sm translate-x-2 scale-95 max-w-0'
            }`}
            style={{
              color: batteryColor,
              fontSize: `${pctSubSize}px`,
            }}
          >
            {isCharging && <Zap className="w-3 h-3 fill-current shrink-0" />}
            <span>{batteryPct}%</span>
          </span>
          <BatteryGlyph
            aria-hidden="true"
            className="transition-colors duration-200 shrink-0"
            style={{
              width: `${Math.round(iconH * 1.1)}px`,
              height: `${iconH}px`,
              color: batteryIconColor,
            }}
            strokeWidth={2}
          />
        </button>

        {config.showWifi && (
          <button
            type="button"
            onClick={onStatusClick}
            aria-label="Wi-Fi Connected — Open Settings"
            className="flex items-center transition-opacity duration-150 cursor-pointer hover:opacity-80 active:scale-[0.98] focus:outline-none border-0 bg-transparent"
            style={{ height: `${iconH}px` }}
          >
            <Wifi
              data-testid="status-wifi"
              aria-hidden="true"
              className="transition-colors duration-200"
              style={{
                width: `${iconH}px`,
                height: `${iconH}px`,
                color: palette.topBarIcon,
              }}
              strokeWidth={2}
            />
          </button>
        )}
      </div>
    </header>
  );
}
