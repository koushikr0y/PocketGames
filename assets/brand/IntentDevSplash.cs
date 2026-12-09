using System.Collections;
using UnityEngine;
using UnityEngine.SceneManagement;
using UnityEngine.UI;

namespace IntentDev.Brand
{
    /// <summary>
    /// Drop-in text-only "intentdev" animated splash for Unity UI (Android, iOS, WebGL, Desktop).
    /// Assign `intentdev_intent` and `intentdev_dev` Sprites to two RectTransform Images inside a #000000 Canvas.
    /// </summary>
    public class IntentDevSplash : MonoBehaviour
    {
        [Header("UI References")]
        [SerializeField] private CanvasGroup rootGroup;
        [SerializeField] private RectTransform intentRect;
        [SerializeField] private CanvasGroup intentGroup;
        [SerializeField] private RectTransform devRect;
        [SerializeField] private CanvasGroup devGroup;

        [Header("Navigation")]
        [SerializeField] private string nextSceneName = "Main";
        [SerializeField] private float slideDistance = 72f;

        private bool _skipped;

        private void Start()
        {
            StartCoroutine(PlaySplash());
        }

        public void Skip() => _skipped = true;

        private IEnumerator PlaySplash()
        {
            Vector2 intentTarget = intentRect.anchoredPosition;
            Vector2 devTarget = devRect.anchoredPosition;

            intentRect.anchoredPosition = intentTarget + new Vector2(-slideDistance, 0f);
            devRect.anchoredPosition = devTarget + new Vector2(slideDistance, 0f);
            intentGroup.alpha = 0f;
            devGroup.alpha = 0f;

            // Phase 1: Split-slide & track-tighten (0.65s)
            float t = 0f;
            const float slideDur = 0.65f;
            while (t < slideDur && !_skipped)
            {
                t += Time.unscaledDeltaTime;
                float u = Mathf.Clamp01(t / slideDur);
                float ease = 1f - Mathf.Pow(1f - u, 3f);
                intentRect.anchoredPosition = Vector2.Lerp(intentTarget + new Vector2(-slideDistance, 0f), intentTarget, ease);
                devRect.anchoredPosition = Vector2.Lerp(devTarget + new Vector2(slideDistance, 0f), devTarget, ease);
                intentGroup.alpha = ease;
                devGroup.alpha = ease;
                yield return null;
            }

            // Phase 2: Soft cyan glow pulse & hold (0.60s)
            t = 0f;
            const float pulseDur = 0.60f;
            while (t < pulseDur && !_skipped)
            {
                t += Time.unscaledDeltaTime;
                float u = Mathf.Clamp01(t / pulseDur);
                float s = 1f + 0.045f * Mathf.Sin(u * Mathf.PI);
                devRect.localScale = new Vector3(s, s, 1f);
                yield return null;
            }
            devRect.localScale = Vector3.one;

            // Phase 3: Cross-fade out (0.28s)
            t = 0f;
            const float fadeDur = 0.28f;
            while (t < fadeDur)
            {
                t += Time.unscaledDeltaTime;
                rootGroup.alpha = 1f - Mathf.Clamp01(t / fadeDur);
                yield return null;
            }

            if (!string.IsNullOrEmpty(nextSceneName))
                SceneManager.LoadScene(nextSceneName);
            else
                gameObject.SetActive(false);
        }
    }
}
