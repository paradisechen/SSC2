import { useCallback, useEffect, useRef, useState } from 'react';
import {
  ArrowLeft,
  ChevronLeft,
  ChevronRight,
  FolderOpen,
  Globe,
  ImagePlus,
  Minus,
  Pencil,
  Plus,
  Search,
  Sparkles,
  Wallpaper,
} from 'lucide-react';
import type { AdaptivePalette, GameItem } from '../types/skyline';
import type { Switch2LayoutMetrics } from '../utils/rp5Layout';
import { SwitchPdfIcon } from './SwitchPdfIcons';
import { BottomControllerGlyph } from './BottomControllerGlyph';
import { vibrateSoftBump, vibrateSoftToggle } from '../utils/haptics';

const CONSOLE_CHOICES = [
  'Nintendo Switch',
  'Nintendo 3DS',
  'GameCube',
  'Wii',
  'Wii U',
  'Nintendo 64',
  'SNES',
  'NES',
  'Game Boy Advance',
  'PSP',
  'PlayStation 2',
  'Android',
];

const ALBUM_CUSTOM_PHOTOS_KEY = 'skyline3_album_custom_photos_v1';

type PickerSourceId = '__steamgriddb__' | '__google__' | '__gallery__';

const PICKER_SOURCE_BUTTONS: { id: PickerSourceId; label: string }[] = [
  { id: '__steamgriddb__', label: 'SteamGridDB' },
  { id: '__google__', label: 'Google Images' },
  { id: '__gallery__', label: 'Gallery / Drive' },
];

interface PhotoEntryItem {
  id: string;
  name: string;
  url: string;
  thumbUrl?: string;
  source?: string;
}

function loadCustomGalleryPhotos(): PhotoEntryItem[] {
  try {
    const raw = localStorage.getItem(ALBUM_CUSTOM_PHOTOS_KEY);
    if (!raw) return [];
    const parsed = JSON.parse(raw);
    if (!Array.isArray(parsed)) return [];
    return parsed
      .filter((x) => x && typeof x.url === 'string')
      .map((x, idx) => ({
        id: String(x.id || `gal-${idx}`),
        name: String(x.name || `Gallery Photo ${idx + 1}`),
        url: String(x.url),
      }));
  } catch {
    return [];
  }
}

function saveCustomGalleryPhoto(name: string, url: string): void {
  try {
    const existing = loadCustomGalleryPhotos();
    const dedup = existing.filter((p) => p.url !== url);
    const next = [{ id: `gal-${Date.now()}`, name, url }, ...dedup].slice(0, 40);
    localStorage.setItem(ALBUM_CUSTOM_PHOTOS_KEY, JSON.stringify(next));
  } catch {
    // ignore storage quota errors
  }
}

interface GameEditOverlayProps {
  isOpen: boolean;
  mode?: 'quick' | 'detail';
  game: GameItem | null;
  palette: AdaptivePalette;
  metrics: Switch2LayoutMetrics;
  onSaveGame: (
    gameId: string,
    updates: {
      title: string;
      coverUrl?: string;
      backgroundUrl?: string;
      platform?: string;
      releaseYear?: string;
    }
  ) => void;
  onClose: () => void;
}

export function GameEditOverlay({
  isOpen,
  mode = 'quick',
  game,
  palette,
  metrics,
  onSaveGame,
  onClose,
}: GameEditOverlayProps) {
  const [rendered, setRendered] = useState(isOpen);
  const [visible, setVisible] = useState(false);
  const [draftTitle, setDraftTitle] = useState(game?.title ?? '');
  const [draftCover, setDraftCover] = useState<string | undefined>(undefined);
  const [draftBg, setDraftBg] = useState<string | undefined>(undefined);
  const [draftPlatform, setDraftPlatform] = useState(game?.platform ?? 'Nintendo Switch');
  const [draftYear, setDraftYear] = useState(game?.releaseYear ?? '2024');
  const [editingTitle, setEditingTitle] = useState(false);

  const [browserTarget, setBrowserTarget] = useState<'cover' | 'bg' | null>(null);
  const [pickerSource, setPickerSource] = useState<PickerSourceId>('__steamgriddb__');
  const [searchTerm, setSearchTerm] = useState('');
  const [editingSearch, setEditingSearch] = useState(false);
  const [pickerPhotos, setPickerPhotos] = useState<PhotoEntryItem[]>([]);
  const [pickerLoading, setPickerLoading] = useState(false);

  const inputRef = useRef<HTMLInputElement>(null);
  const searchInputRef = useRef<HTMLInputElement>(null);
  const pickerFileInputRef = useRef<HTMLInputElement>(null);
  const coverFileInputRef = useRef<HTMLInputElement>(null);
  const bgFileInputRef = useRef<HTMLInputElement>(null);
  const searchSeqRef = useRef(0);

  const markFilePickerOpen = useCallback((open: boolean) => {
    const winFlags = window as Window & { __skylineFilePickerOpen?: boolean };
    winFlags.__skylineFilePickerOpen = open;
    if (open) {
      const clearOnFocus = () => {
        window.setTimeout(() => {
          winFlags.__skylineFilePickerOpen = false;
        }, 500);
        window.removeEventListener('focus', clearOnFocus);
      };
      window.addEventListener('focus', clearOnFocus, { once: true });
    }
  }, []);

  const loadPickerSource = useCallback(
    async (src: PickerSourceId, which: 'cover' | 'bg', customQuery?: string) => {
      const seq = ++searchSeqRef.current;
      setPickerSource(src);
      setPickerLoading(true);
      const q = (customQuery ?? (searchTerm || draftTitle || game?.title || '')).trim();

      if (src === '__gallery__') {
        const saved = loadCustomGalleryPhotos();
        const folderCandidates = [
          '/storage/emulated/0/Pictures/Screenshots',
          '/storage/emulated/0/Pictures',
          '/storage/emulated/0/Download',
          '/storage/emulated/0/DCIM/Camera',
        ];
        let localPhotos: PhotoEntryItem[] = [];
        for (const dir of folderCandidates) {
          try {
            const res = await fetch(`/api/album/photos?dir=${encodeURIComponent(dir)}&includeDirs=0`);
            if (!res.ok) continue;
            const json = (await res.json()) as { exists?: boolean; photos?: PhotoEntryItem[] };
            if (json.exists && Array.isArray(json.photos) && json.photos.length > 0) {
              localPhotos = [...localPhotos, ...json.photos];
            }
          } catch {
            // ignore inaccessible folders
          }
        }
        if (searchSeqRef.current !== seq) return;
        const merged = [...saved, ...localPhotos];
        const seen = new Set<string>();
        const deduped = merged.filter((p) => {
          if (!p.url || seen.has(p.url)) return false;
          seen.add(p.url);
          return true;
        });
        setPickerPhotos(deduped);
        setPickerLoading(false);
        return;
      }

      if (!q) {
        setPickerPhotos([]);
        setPickerLoading(false);
        return;
      }

      try {
        const apiSource = src === '__google__' ? 'google' : 'steamgriddb';
        const res = await fetch(
          `/api/artwork/search?q=${encodeURIComponent(q)}&source=${apiSource}&kind=${which}`
        );
        const json = res.ok
          ? ((await res.json()) as { results?: PhotoEntryItem[] })
          : { results: [] };
        if (searchSeqRef.current !== seq) return;
        setPickerPhotos(Array.isArray(json.results) ? json.results : []);
      } catch {
        if (searchSeqRef.current === seq) setPickerPhotos([]);
      } finally {
        if (searchSeqRef.current === seq) setPickerLoading(false);
      }
    },
    [draftTitle, game?.title, searchTerm]
  );

  const openArtworkPicker = useCallback(
    (which: 'cover' | 'bg') => {
      vibrateSoftToggle();
      const baseTitle = (draftTitle || game?.title || '').trim();
      setBrowserTarget(which);
      setSearchTerm(baseTitle);
      setEditingSearch(false);
      void loadPickerSource('__steamgriddb__', which, baseTitle);
    },
    [draftTitle, game?.title, loadPickerSource]
  );

  useEffect(() => {
    if (isOpen && game) {
      setRendered(true);
      setDraftTitle(game.title);
      setDraftCover(game.coverUrl);
      setDraftBg(game.backgroundUrl || game.coverUrl);
      setDraftPlatform(game.platform || 'Nintendo Switch');
      setDraftYear(game.releaseYear || '2024');
      setEditingTitle(false);
      setEditingSearch(false);
      setBrowserTarget(null);
      const raf = requestAnimationFrame(() => {
        requestAnimationFrame(() => setVisible(true));
      });
      return () => cancelAnimationFrame(raf);
    }
    setVisible(false);
    const timer = window.setTimeout(() => setRendered(false), 160);
    return () => window.clearTimeout(timer);
  }, [isOpen, game?.id]);

  useEffect(() => {
    if (!isOpen) return;
    const onKey = (e: KeyboardEvent) => {
      const target = e.target as HTMLElement | null;
      const isTextInput = Boolean(target && (target.tagName === 'INPUT' || target.tagName === 'TEXTAREA'));
      if (isTextInput) {
        if (e.key === 'Escape') {
          e.preventDefault();
          e.stopPropagation();
          e.stopImmediatePropagation();
          target?.blur();
          if (editingTitle) setEditingTitle(false);
          if (editingSearch) setEditingSearch(false);
        }
        return;
      }
      const lower = e.key.toLowerCase();
      if (browserTarget && (lower === 'q' || e.key === '[' || lower === 'e' || e.key === ']')) {
        e.preventDefault();
        e.stopPropagation();
        vibrateSoftToggle();
        const dir = lower === 'q' || e.key === '[' ? -1 : 1;
        const curIdx = PICKER_SOURCE_BUTTONS.findIndex((p) => p.id === pickerSource);
        const safeIdx = curIdx >= 0 ? curIdx : 0;
        const nextIdx = (safeIdx + dir + PICKER_SOURCE_BUTTONS.length) % PICKER_SOURCE_BUTTONS.length;
        void loadPickerSource(PICKER_SOURCE_BUTTONS[nextIdx].id, browserTarget);
        return;
      }
      if (e.key === 'Escape' || e.key === 'Backspace' || lower === 'b') {
        e.preventDefault();
        e.stopPropagation();
        e.stopImmediatePropagation();
        vibrateSoftBump();
        if (editingSearch) setEditingSearch(false);
        else if (browserTarget) setBrowserTarget(null);
        else if (editingTitle) setEditingTitle(false);
        else onClose();
      }
    };
    window.addEventListener('keydown', onKey, true);
    return () => window.removeEventListener('keydown', onKey, true);
  }, [isOpen, editingTitle, editingSearch, browserTarget, pickerSource, loadPickerSource, onClose]);

  if (!rendered || !game) return null;

  const h = metrics.viewportHeight;
  const artSize = Math.max(96, Math.round(h * (mode === 'detail' ? 0.17 : 0.19)));
  const sheetPadX = Math.max(24, Math.round(metrics.screenMargin * 0.95));
  const displayCover = draftCover || game.coverUrl;
  const displayBg = draftBg || game.backgroundUrl || game.coverUrl;

  const compressImageFileToDataUrl = (file: File, maxDim: number): Promise<string> =>
    new Promise((resolve, reject) => {
      const objectUrl = URL.createObjectURL(file);
      const img = new Image();
      img.onload = () => {
        const scale = Math.min(1, maxDim / Math.max(img.width || 1, img.height || 1));
        const w = Math.max(1, Math.round((img.width || maxDim) * scale));
        const hPx = Math.max(1, Math.round((img.height || maxDim) * scale));
        try {
          const canvas = document.createElement('canvas');
          canvas.width = w;
          canvas.height = hPx;
          const ctx = canvas.getContext('2d');
          if (ctx) {
            ctx.drawImage(img, 0, 0, w, hPx);
            const dataUrl = canvas.toDataURL('image/jpeg', 0.84);
            URL.revokeObjectURL(objectUrl);
            return resolve(dataUrl);
          }
        } catch {
          // Fallback to FileReader below
        }
        URL.revokeObjectURL(objectUrl);
        const reader = new FileReader();
        reader.onerror = () => reject(new Error('Read failed'));
        reader.onload = () => resolve(typeof reader.result === 'string' ? reader.result : '');
        reader.readAsDataURL(file);
      };
      img.onerror = () => {
        URL.revokeObjectURL(objectUrl);
        const reader = new FileReader();
        reader.onerror = () => reject(new Error('Read failed'));
        reader.onload = () => resolve(typeof reader.result === 'string' ? reader.result : '');
        reader.readAsDataURL(file);
      };
      img.src = objectUrl;
    });

  const handleUploadedFile = (which: 'cover' | 'bg', file?: File) => {
    markFilePickerOpen(false);
    if (!file) return;
    const maxDim = which === 'bg' ? 960 : 560;
    compressImageFileToDataUrl(file, maxDim)
      .then((compressed) => {
        if (compressed) {
          saveCustomGalleryPhoto(
            file.name || (which === 'bg' ? 'Background Wallpaper' : 'Cover Art'),
            compressed
          );
          if (which === 'cover') setDraftCover(compressed);
          else setDraftBg(compressed);
          setBrowserTarget(null);
        }
      })
      .catch(() => {});
  };

  const handleCoverUpload = (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.currentTarget.value = '';
    handleUploadedFile('cover', file);
  };

  const handleBgUpload = (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.currentTarget.value = '';
    handleUploadedFile('bg', file);
  };

  const handleActivePickerUpload = (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.currentTarget.value = '';
    handleUploadedFile(browserTarget === 'bg' ? 'bg' : 'cover', file);
  };

  const stepPlatform = (dir: -1 | 1) => {
    vibrateSoftToggle();
    const idx = CONSOLE_CHOICES.indexOf(draftPlatform);
    const cur = idx >= 0 ? idx : 0;
    const next = (cur + dir + CONSOLE_CHOICES.length) % CONSOLE_CHOICES.length;
    setDraftPlatform(CONSOLE_CHOICES[next]);
  };

  const stepYear = (dir: -1 | 1) => {
    vibrateSoftToggle();
    const parsed = parseInt(draftYear, 10);
    const base = !Number.isNaN(parsed) && parsed >= 1970 && parsed <= 2035 ? parsed : 2024;
    const next = Math.max(1972, Math.min(2032, base + dir));
    setDraftYear(String(next));
  };

  const handleApplyPickedUrl = (urlVal: string, label?: string) => {
    const clean = urlVal.trim();
    if (!clean) return;
    vibrateSoftToggle();
    if (pickerSource === '__gallery__' || clean.startsWith('data:')) {
      saveCustomGalleryPhoto(label || draftTitle || game.title, clean);
    }
    if (browserTarget === 'cover') setDraftCover(clean);
    else if (browserTarget === 'bg') setDraftBg(clean);
    setBrowserTarget(null);
  };

  const handleCommitSave = () => {
    vibrateSoftBump();
    onSaveGame(game.id, {
      title: draftTitle.trim() || game.title,
      coverUrl: displayCover,
      backgroundUrl: displayBg,
      ...(mode === 'detail'
        ? {
            platform: draftPlatform.trim() || game.platform,
            releaseYear: draftYear.trim() || game.releaseYear,
          }
        : {}),
    });
    onClose();
  };

  return (
    <div
      role="dialog"
      aria-modal="true"
      aria-label={mode === 'detail' ? 'Edit Info' : 'Edit Game'}
      data-testid="game-edit-overlay"
      data-edit-mode={mode}
      className="absolute inset-0 z-50 flex flex-col justify-end overflow-hidden"
    >
      <div
        onClick={onClose}
        className="absolute inset-0 bg-black/60"
        style={{
          opacity: visible ? 1 : 0,
          transition: 'opacity 160ms ease-out',
          willChange: 'opacity',
        }}
      />

      <div
        className="relative z-10 w-full flex flex-col justify-between"
        style={{
          height: browserTarget ? '82%' : mode === 'detail' ? '70%' : '58%',
          backgroundColor: palette.overlaySheetBg,
          color: palette.overlayText,
          transform: visible ? 'translate3d(0, 0%, 0)' : 'translate3d(0, 100%, 0)',
          transition: 'transform 180ms cubic-bezier(0.16, 1, 0.3, 1), height 180ms ease-out',
          willChange: 'transform',
          borderTop: `1px solid ${palette.overlayDivider}`,
        }}
        onClick={(e) => e.stopPropagation()}
      >
        {/* Top Header */}
        <div style={{ paddingLeft: `${sheetPadX}px`, paddingRight: `${sheetPadX}px` }}>
          <div
            className="flex items-center justify-between"
            style={{
              paddingTop: `${Math.max(12, Math.round(h * 0.022))}px`,
              paddingBottom: `${Math.max(10, Math.round(h * 0.018))}px`,
            }}
          >
            <div className="flex items-center gap-3">
              {browserTarget && (
                <button
                  type="button"
                  onClick={() => setBrowserTarget(null)}
                  className="flex items-center gap-1.5 px-2.5 py-1 rounded-md text-xs font-ud-semibold cursor-pointer hover:opacity-80"
                  style={{ backgroundColor: palette.overlayCardBg, color: palette.overlayText }}
                >
                  <ArrowLeft className="w-3.5 h-3.5" />
                  <span>Back</span>
                </button>
              )}
              <h2
                className="font-ud-semibold tracking-tight"
                style={{ fontSize: `${Math.max(16, Math.round(h * 0.032))}px` }}
              >
                {browserTarget
                  ? browserTarget === 'cover'
                    ? 'Select Main Photo'
                    : 'Select Game Background'
                  : mode === 'detail'
                    ? 'Edit Info'
                    : 'Edit Game'}
              </h2>
            </div>
            {browserTarget && (
              <span className="text-[11px] font-ud-medium truncate max-w-[46%]" style={{ color: palette.overlayMuted }}>
                {pickerSource === '__steamgriddb__'
                  ? `SteamGridDB · ${searchTerm || draftTitle}`
                  : pickerSource === '__google__'
                    ? `Google Images · ${searchTerm || draftTitle}`
                    : 'Gallery / Drive'}
              </span>
            )}
          </div>
          <div className="w-full h-px" style={{ backgroundColor: palette.overlayDivider }} />
        </div>

        {/* Hidden native file inputs for Gallery / Drive Upload */}
        <input
          ref={coverFileInputRef}
          type="file"
          accept="image/*"
          onChange={handleCoverUpload}
          className="hidden"
        />
        <input
          ref={bgFileInputRef}
          type="file"
          accept="image/*"
          onChange={handleBgUpload}
          className="hidden"
        />
        <input
          ref={pickerFileInputRef}
          type="file"
          accept="image/*"
          onChange={handleActivePickerUpload}
          className="hidden"
        />

        {browserTarget ? (
          <div
            className="flex-1 flex flex-col gap-2.5 py-2.5 min-h-0"
            style={{ paddingLeft: `${sheetPadX}px`, paddingRight: `${sheetPadX}px` }}
          >
            {/* Clean 3-Option Same-Line Picker Bar: SteamGridDB | Google Images | Gallery / Drive (+ Quick Game Name Search) */}
            <div className="flex items-center gap-2 shrink-0 flex-nowrap overflow-x-auto no-scrollbar">
              {PICKER_SOURCE_BUTTONS.map((srcBtn) => {
                const active = pickerSource === srcBtn.id;
                const IconComp =
                  srcBtn.id === '__steamgriddb__'
                    ? Sparkles
                    : srcBtn.id === '__google__'
                      ? Globe
                      : FolderOpen;
                return (
                  <button
                    key={srcBtn.id}
                    type="button"
                    data-testid={`game-edit-source-${srcBtn.id}`}
                    onClick={() => {
                      if (srcBtn.id === '__gallery__') {
                        void loadPickerSource('__gallery__', browserTarget);
                        markFilePickerOpen(true);
                        pickerFileInputRef.current?.click();
                      } else {
                        void loadPickerSource(srcBtn.id, browserTarget);
                      }
                    }}
                    className="flex items-center gap-2 px-4 py-2 rounded-lg text-xs font-ud-bold cursor-pointer transition-all shrink-0 whitespace-nowrap"
                    style={{
                      backgroundColor: active ? palette.borderPrimary : palette.overlayCardBg,
                      color: active ? '#FFFFFF' : palette.overlayText,
                      border: `1px solid ${active ? palette.borderPrimary : palette.overlayDivider}`,
                    }}
                  >
                    <IconComp className="w-3.5 h-3.5 shrink-0" />
                    <span>{srcBtn.label}</span>
                  </button>
                );
              })}

              <div className="ml-auto flex items-center gap-1.5 shrink-0">
                {editingSearch ? (
                  <form
                    onSubmit={(e) => {
                      e.preventDefault();
                      setEditingSearch(false);
                      const nextSrc = pickerSource === '__gallery__' ? '__steamgriddb__' : pickerSource;
                      void loadPickerSource(nextSrc, browserTarget, searchTerm);
                    }}
                    className="flex items-center gap-1.5"
                  >
                    <input
                      ref={searchInputRef}
                      type="text"
                      value={searchTerm}
                      onChange={(e) => setSearchTerm(e.target.value)}
                      placeholder="Game name..."
                      autoFocus
                      className="px-3 py-1.5 rounded-lg text-xs font-ud-medium focus:outline-none w-44"
                      style={{
                        backgroundColor: palette.overlayCardBg,
                        color: palette.overlayText,
                        border: `1.5px solid ${palette.borderPrimary}`,
                      }}
                    />
                    <button
                      type="submit"
                      className="px-3 py-1.5 rounded-lg text-xs font-ud-bold text-white cursor-pointer"
                      style={{ backgroundColor: palette.borderPrimary }}
                    >
                      Search
                    </button>
                  </form>
                ) : (
                  <button
                    type="button"
                    data-testid="game-edit-search-name-btn"
                    onClick={() => {
                      vibrateSoftToggle();
                      setEditingSearch(true);
                      window.setTimeout(() => searchInputRef.current?.focus(), 30);
                    }}
                    className="flex items-center gap-1.5 px-3 py-2 rounded-lg text-xs font-ud-semibold cursor-pointer hover:opacity-85 shrink-0"
                    style={{
                      backgroundColor: palette.overlayCardBg,
                      color: palette.overlayText,
                      border: `1px solid ${palette.overlayDivider}`,
                    }}
                  >
                    <Search className="w-3.5 h-3.5" />
                    <span>Search Name</span>
                  </button>
                )}
              </div>
            </div>

            {/* Visual Artwork / Gallery Grid */}
            <div
              className="flex-1 overflow-y-auto rounded-lg p-2.5 min-h-0"
              style={{
                backgroundColor: palette.overlayCardBg,
                border: `1px solid ${palette.overlayDivider}`,
              }}
            >
              {pickerLoading ? (
                <div
                  className="h-full flex items-center justify-center text-xs font-ud-medium"
                  style={{ color: palette.overlayMuted }}
                >
                  Searching {pickerSource === '__google__' ? 'Google Images' : pickerSource === '__steamgriddb__' ? 'SteamGridDB' : 'Gallery'} for "{searchTerm || draftTitle}"...
                </div>
              ) : pickerPhotos.length === 0 ? (
                <div className="h-full flex flex-col items-center justify-center gap-2.5 text-center px-4">
                  <p className="text-xs font-ud-semibold" style={{ color: palette.overlayText }}>
                    {pickerSource === '__gallery__'
                      ? 'Select a photo or wallpaper directly from your device Gallery / Drive'
                      : `No artwork matches found for "${searchTerm || draftTitle}"`}
                  </p>
                  <div className="flex items-center gap-2">
                    <button
                      type="button"
                      onClick={() => {
                        markFilePickerOpen(true);
                        pickerFileInputRef.current?.click();
                      }}
                      className="inline-flex items-center gap-1.5 px-4 py-1.5 rounded-full text-xs font-ud-bold text-white cursor-pointer hover:opacity-90"
                      style={{ backgroundColor: palette.borderPrimary }}
                    >
                      <FolderOpen className="w-3.5 h-3.5" />
                      <span>Upload from Gallery / Drive</span>
                    </button>
                    {pickerSource === '__steamgriddb__' && (
                      <button
                        type="button"
                        onClick={() => void loadPickerSource('__google__', browserTarget)}
                        className="inline-flex items-center gap-1.5 px-4 py-1.5 rounded-full text-xs font-ud-bold cursor-pointer hover:opacity-90"
                        style={{
                          backgroundColor: palette.overlaySheetBg,
                          color: palette.overlayText,
                          border: `1px solid ${palette.overlayDivider}`,
                        }}
                      >
                        <Globe className="w-3.5 h-3.5" />
                        <span>Try Google Images</span>
                      </button>
                    )}
                  </div>
                </div>
              ) : (
                <div className="grid grid-cols-4 sm:grid-cols-5 gap-2.5">
                  {pickerPhotos.map((photo) => (
                    <button
                      key={photo.id}
                      type="button"
                      onClick={() => handleApplyPickedUrl(photo.url, photo.name)}
                      className="group relative flex flex-col overflow-hidden rounded-lg cursor-pointer hover:scale-[1.02] transition-transform"
                      style={{
                        backgroundColor: palette.overlaySheetBg,
                        border: `1px solid ${palette.overlayDivider}`,
                      }}
                    >
                      <div
                        className={`w-full bg-black/30 overflow-hidden ${
                          browserTarget === 'cover' ? 'aspect-[3/4]' : 'aspect-video'
                        }`}
                      >
                        <img
                          src={photo.thumbUrl || photo.url}
                          alt={photo.name}
                          referrerPolicy="no-referrer"
                          className="w-full h-full object-cover block"
                          loading="lazy"
                        />
                      </div>
                      <span className="px-1.5 py-1 text-[10px] font-ud-medium truncate w-full text-left">
                        {photo.name}
                      </span>
                    </button>
                  ))}
                </div>
              )}
            </div>
          </div>
        ) : (
          /* Centered Artwork + Game Background Side-by-Side + Metadata Below */
          <div
            className="flex-1 flex flex-col items-center justify-center gap-3 min-h-0"
            style={{ paddingLeft: `${sheetPadX}px`, paddingRight: `${sheetPadX}px` }}
          >
            <div className="flex items-center justify-center gap-6">
              {/* Main Photo (Cover) */}
              <div className="flex flex-col items-center gap-1.5">
                <button
                  type="button"
                  data-testid="game-edit-cover-btn"
                  aria-label="Choose main photo from SteamGridDB, Google Images, or Gallery"
                  onClick={() => openArtworkPicker('cover')}
                  className="relative block overflow-hidden cursor-pointer transition-transform duration-150 hover:scale-[1.03]"
                  style={{
                    width: `${artSize}px`,
                    height: `${artSize}px`,
                    borderRadius: '10px',
                    border: `3px solid ${palette.borderPrimary}`,
                    backgroundColor: palette.overlayCardBg,
                  }}
                >
                  <img
                    src={displayCover}
                    alt={draftTitle || game.title}
                    referrerPolicy="no-referrer"
                    className="w-full h-full object-cover block"
                  />
                  <span className="absolute inset-x-0 bottom-0 py-1 px-2 bg-black/75 text-white flex items-center justify-center gap-1 text-[10px] font-ud-semibold pointer-events-none">
                    <ImagePlus className="w-3 h-3" />
                    <span>Main Photo</span>
                  </span>
                </button>
                <div className="flex items-center gap-1.5">
                  <button
                    type="button"
                    data-testid="game-edit-cover-browse"
                    onClick={() => openArtworkPicker('cover')}
                    className="flex items-center gap-1 px-2.5 py-0.5 rounded-md text-[10px] font-ud-semibold cursor-pointer hover:opacity-85"
                    style={{
                      backgroundColor: palette.overlayCardBg,
                      color: palette.overlayText,
                      border: `1px solid ${palette.overlayDivider}`,
                    }}
                  >
                    <Sparkles className="w-3 h-3" />
                    <span>Search / Gallery</span>
                  </button>
                  <button
                    type="button"
                    onClick={() => {
                      markFilePickerOpen(true);
                      coverFileInputRef.current?.click();
                    }}
                    className="flex items-center gap-1 px-2 py-0.5 rounded-md text-[10px] font-ud-semibold cursor-pointer hover:opacity-85"
                    style={{
                      backgroundColor: palette.overlayCardBg,
                      color: palette.overlayText,
                      border: `1px solid ${palette.overlayDivider}`,
                    }}
                  >
                    <FolderOpen className="w-3 h-3" />
                    <span>Upload</span>
                  </button>
                </div>
              </div>

              {/* Game Background */}
              <div className="flex flex-col items-center gap-1.5">
                <button
                  type="button"
                  data-testid="game-edit-bg-btn"
                  aria-label="Choose game background from SteamGridDB, Google Images, or Gallery"
                  onClick={() => openArtworkPicker('bg')}
                  className="relative block overflow-hidden cursor-pointer transition-transform duration-150 hover:scale-[1.03]"
                  style={{
                    width: `${Math.round(artSize * 1.68)}px`,
                    height: `${artSize}px`,
                    borderRadius: '10px',
                    border: `3px solid ${palette.dockRingColor}`,
                    backgroundColor: palette.overlayCardBg,
                  }}
                >
                  <img
                    src={displayBg}
                    alt="Game Background"
                    referrerPolicy="no-referrer"
                    className="w-full h-full object-cover block"
                  />
                  <span className="absolute inset-x-0 bottom-0 py-1 px-2 bg-black/75 text-white flex items-center justify-center gap-1 text-[10px] font-ud-semibold pointer-events-none">
                    <Wallpaper className="w-3 h-3" />
                    <span>Game Background</span>
                  </span>
                </button>
                <div className="flex items-center gap-1.5">
                  <button
                    type="button"
                    data-testid="game-edit-bg-browse"
                    onClick={() => openArtworkPicker('bg')}
                    className="flex items-center gap-1 px-2.5 py-0.5 rounded-md text-[10px] font-ud-semibold cursor-pointer hover:opacity-85"
                    style={{
                      backgroundColor: palette.overlayCardBg,
                      color: palette.overlayText,
                      border: `1px solid ${palette.overlayDivider}`,
                    }}
                  >
                    <Sparkles className="w-3 h-3" />
                    <span>Search / Gallery</span>
                  </button>
                  <button
                    type="button"
                    onClick={() => {
                      markFilePickerOpen(true);
                      bgFileInputRef.current?.click();
                    }}
                    className="flex items-center gap-1 px-2 py-0.5 rounded-md text-[10px] font-ud-semibold cursor-pointer hover:opacity-85"
                    style={{
                      backgroundColor: palette.overlayCardBg,
                      color: palette.overlayText,
                      border: `1px solid ${palette.overlayDivider}`,
                    }}
                  >
                    <FolderOpen className="w-3 h-3" />
                    <span>Upload</span>
                  </button>
                </div>
              </div>
            </div>

            {/* Game Name (only metadata shown in quick mode) */}
            <div className="flex flex-col items-center gap-2 w-full max-w-md">
              {editingTitle ? (
                <form
                  onSubmit={(e) => {
                    e.preventDefault();
                    setEditingTitle(false);
                  }}
                  className="flex items-center gap-2 w-full justify-center"
                >
                  <input
                    ref={inputRef}
                    type="text"
                    data-testid="game-edit-title-input"
                    value={draftTitle}
                    onChange={(e) => setDraftTitle(e.target.value)}
                    onBlur={() => {
                      window.getSelection()?.removeAllRanges();
                      setEditingTitle(false);
                    }}
                    maxLength={60}
                    autoFocus
                    className="px-3.5 py-2 rounded-lg text-sm font-ud-semibold text-center focus:outline-none flex-1"
                    style={{
                      backgroundColor: palette.overlayCardBg,
                      color: palette.overlayText,
                      border: `2px solid ${palette.borderPrimary}`,
                    }}
                  />
                </form>
              ) : (
                <button
                  type="button"
                  data-testid="game-edit-open-keyboard"
                  onClick={() => {
                    vibrateSoftToggle();
                    setEditingTitle(true);
                    window.setTimeout(() => inputRef.current?.focus(), 30);
                  }}
                  className="w-full flex items-center justify-center gap-2.5 px-5 py-2 rounded-lg cursor-pointer transition-colors hover:opacity-85"
                  style={{
                    backgroundColor: palette.overlayCardBg,
                    color: palette.overlayText,
                    border: `1px solid ${palette.overlayDivider}`,
                  }}
                >
                  <span
                    className="font-ud-semibold truncate max-w-sm"
                    style={{ fontSize: `${Math.max(15, Math.round(h * 0.026))}px` }}
                  >
                    {draftTitle || game.title}
                  </span>
                  <Pencil className="w-3.5 h-3.5 shrink-0 opacity-75" />
                </button>
              )}

              {/* Console Type & Release Year — Simple Nintendo-style options shown ONLY from Game Page -> Edit Info */}
              {mode === 'detail' && (
                <div className="w-full flex flex-col gap-2">
                  <div
                    data-testid="game-edit-console-row"
                    className="w-full flex items-center justify-between px-4 py-1.5 rounded-lg"
                    style={{
                      backgroundColor: palette.overlayCardBg,
                      border: `1px solid ${palette.overlayDivider}`,
                    }}
                  >
                    <span className="text-xs font-ud-medium" style={{ color: palette.overlayMuted }}>
                      Console
                    </span>
                    <div className="flex items-center gap-2">
                      <button
                        type="button"
                        data-testid="game-edit-console-prev"
                        onClick={() => stepPlatform(-1)}
                        aria-label="Previous console"
                        className="w-7 h-7 rounded-md flex items-center justify-center cursor-pointer hover:opacity-80"
                        style={{ backgroundColor: palette.overlaySheetBg, color: palette.overlayText }}
                      >
                        <ChevronLeft className="w-4 h-4" />
                      </button>
                      <span
                        data-testid="game-edit-console-value"
                        className="min-w-[144px] text-center text-xs font-ud-bold"
                        style={{ color: palette.overlayText }}
                      >
                        {draftPlatform}
                      </span>
                      <button
                        type="button"
                        data-testid="game-edit-console-next"
                        onClick={() => stepPlatform(1)}
                        aria-label="Next console"
                        className="w-7 h-7 rounded-md flex items-center justify-center cursor-pointer hover:opacity-80"
                        style={{ backgroundColor: palette.overlaySheetBg, color: palette.overlayText }}
                      >
                        <ChevronRight className="w-4 h-4" />
                      </button>
                    </div>
                  </div>

                  <div
                    data-testid="game-edit-year-row"
                    className="w-full flex items-center justify-between px-4 py-1.5 rounded-lg"
                    style={{
                      backgroundColor: palette.overlayCardBg,
                      border: `1px solid ${palette.overlayDivider}`,
                    }}
                  >
                    <span className="text-xs font-ud-medium" style={{ color: palette.overlayMuted }}>
                      Year
                    </span>
                    <div className="flex items-center gap-2">
                      <button
                        type="button"
                        data-testid="game-edit-year-prev"
                        onClick={() => stepYear(-1)}
                        aria-label="Previous year"
                        className="w-7 h-7 rounded-md flex items-center justify-center cursor-pointer hover:opacity-80"
                        style={{ backgroundColor: palette.overlaySheetBg, color: palette.overlayText }}
                      >
                        <Minus className="w-3.5 h-3.5" />
                      </button>
                      <input
                        type="text"
                        data-testid="game-edit-year-input"
                        aria-label="Release year"
                        value={draftYear}
                        onChange={(e) => setDraftYear(e.target.value.replace(/[^0-9]/g, '').slice(0, 4))}
                        className="w-[144px] text-center text-xs font-ud-bold bg-transparent focus:outline-none"
                        style={{ color: palette.overlayText }}
                      />
                      <button
                        type="button"
                        data-testid="game-edit-year-next"
                        onClick={() => stepYear(1)}
                        aria-label="Next year"
                        className="w-7 h-7 rounded-md flex items-center justify-center cursor-pointer hover:opacity-80"
                        style={{ backgroundColor: palette.overlaySheetBg, color: palette.overlayText }}
                      >
                        <Plus className="w-3.5 h-3.5" />
                      </button>
                    </div>
                  </div>
                </div>
              )}

              {/* Save Button */}
              <button
                type="button"
                data-testid="game-edit-save"
                onClick={handleCommitSave}
                className="px-7 py-1.5 rounded-full text-xs font-ud-bold text-white cursor-pointer hover:opacity-90 active:scale-95 transition-transform"
                style={{ backgroundColor: palette.borderPrimary }}
              >
                Save
              </button>
            </div>
          </div>
        )}

        {/* Bottom Footer Row matching UserSelectOverlay */}
        <div style={{ paddingLeft: `${sheetPadX}px`, paddingRight: `${sheetPadX}px` }}>
          <div className="w-full h-px" style={{ backgroundColor: palette.overlayDivider }} />
          <div
            className="flex items-center justify-between"
            style={{ height: `${Math.max(40, Math.round(h * 0.085))}px` }}
          >
            <BottomControllerGlyph size={metrics.helpIconSize} color={palette.overlayText} />

            <div className="flex items-center gap-6">
              <button
                type="button"
                onClick={() => {
                  vibrateSoftBump();
                  if (browserTarget) setBrowserTarget(null);
                  else onClose();
                }}
                className="flex items-center gap-2 cursor-pointer hover:opacity-75"
              >
                <SwitchPdfIcon
                  button="B"
                  size={Math.max(20, Math.round(metrics.helpIconSize * 0.65))}
                  fillColor={palette.overlayText}
                  cutoutColor={palette.overlaySheetBg}
                />
                <span
                  className="font-ud-semibold"
                  style={{ fontSize: `${metrics.helpFontSize}px`, color: palette.overlayText }}
                >
                  Close
                </span>
              </button>
              {!browserTarget && (
                <button
                  type="button"
                  onClick={handleCommitSave}
                  className="flex items-center gap-2 cursor-pointer hover:opacity-75"
                >
                  <SwitchPdfIcon
                    button="A"
                    size={Math.max(20, Math.round(metrics.helpIconSize * 0.65))}
                    fillColor={palette.overlayText}
                    cutoutColor={palette.overlaySheetBg}
                  />
                  <span
                    className="font-ud-semibold"
                    style={{ fontSize: `${metrics.helpFontSize}px`, color: palette.overlayText }}
                  >
                    Save
                  </span>
                </button>
              )}
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}
