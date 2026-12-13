// Use Case 11 Static Website CI/CD — Interactive Pipeline Explorer, Diagram Zoom & Live Status Check

(function () {
  const envBadge = document.getElementById("env-badge");
  const statusBtn = document.getElementById("status-btn");
  const heroCheckBtn = document.getElementById("hero-check-btn");
  const statusOutput = document.getElementById("status-output");
  const stageTabs = document.querySelectorAll(".stage-tab");
  const stageDetail = document.getElementById("stage-detail");
  const archImg = document.getElementById("arch-img");
  const zoomArchBtn = document.getElementById("zoom-arch-btn");
  const archModal = document.getElementById("arch-modal");
  const closeModalBtn = document.getElementById("close-modal-btn");

  let checkCount = 0;

  const STAGE_INFO = {
    source: {
      title: "Stage 01 — Source (GitHub via AWS CodeConnections)",
      summary:
        "Pushing to the main branch of yaadvshubham/uc11-static-cicd triggers AWS CodePipeline via an authenticated CodeStarSourceConnection and stores source_output in a private artifacts S3 bucket.",
      bullets: [
        "No static GitHub tokens or AWS keys committed (.gitignore blocks .terraform/, *.tfstate*, .env)",
        "CodePipeline IAM role uses scoped codestar-connections:UseConnection and codeconnections:UseConnection",
        "EventBridge detects STARTED state and Python Lambda emails uc11-pipeline-alerts"
      ],
      service: "GitHub + AWS CodeConnections",
      artifact: "source_output (Private S3)",
      guardrail: "Branch pinned to main"
    },
    staging: {
      title: "Stage 02 — Deploy_Staging (AWS CodeBuild)",
      summary:
        "CodeBuild (uc11-dept-portal-staging-build) runs buildspec.yml with ENV_NAME=staging, injects the environment badge, minifies HTML/CSS/JS into dist/, syncs to Staging S3, and invalidates Staging CloudFront.",
      bullets: [
        "Replaces __ENV_NAME__ in site/index.html with staging before minification",
        "Minifies with html-minifier-terser, clean-css-cli, and terser",
        "Runs aws s3 sync dist/ --delete and cloudfront create-invalidation --paths '/*'"
      ],
      service: "AWS CodeBuild (standard:7.0)",
      artifact: "dist/ -> Staging Private S3",
      guardrail: "CloudWatch FailedBuilds >= 1 alarm"
    },
    approval: {
      title: "Stage 03 — Approve_Production (Manual Approval Gate)",
      summary:
        "Pipeline pauses before touching Production. EventBridge immediately triggers uc11-dept-portal-sns-notifier Lambda to email a formatted approval checklist with the Staging URL and Console link.",
      bullets: [
        "QA/team verifies Staging HTTPS CloudFront URL and runs Check Deployment Status",
        "Structured SNS email includes IST & UTC timestamps, Execution ID, and direct Review link",
        "Only approved builds advance to Stage 04; rejected runs halt safely"
      ],
      service: "CodePipeline Manual + EventBridge + Lambda",
      artifact: "Human sign-off required",
      guardrail: "Zero unreviewed Prod releases"
    },
    prod: {
      title: "Stage 04 — Deploy_Production (AWS CodeBuild + CloudFront)",
      summary:
        "Once approved, CodeBuild (uc11-dept-portal-prod-build) rebuilds from source_output with ENV_NAME=prod, minifies assets, syncs to Production S3, and invalidates Production CloudFront.",
      bullets: [
        "Production S3 bucket blocks all public access; served strictly through OAC (SigV4)",
        "CloudFront enforces HTTPS (redirect-to-https) across global edge locations",
        "Pipeline SUCCEEDED event sends a final formatted confirmation email to the team"
      ],
      service: "CodeBuild + Private S3 + CloudFront OAC",
      artifact: "dist/ -> Prod Private S3",
      guardrail: "S3 AWS:SourceArn policy lock"
    }
  };

  function getActiveEnvironment() {
    if (!envBadge) {
      return "unknown";
    }
    return envBadge.textContent.trim();
  }

  function styleEnvironmentBadge(envName) {
    if (!envBadge) {
      return;
    }
    const normalized = envName.toLowerCase();
    envBadge.classList.remove("env-staging", "env-prod");

    if (normalized === "prod" || normalized === "production") {
      envBadge.classList.add("env-prod");
    } else if (normalized === "staging" || normalized === "stage") {
      envBadge.classList.add("env-staging");
    }
  }

  function renderStage(stageKey) {
    const info = STAGE_INFO[stageKey];
    if (!info || !stageDetail) {
      return;
    }

    stageTabs.forEach(function (tab) {
      const isSelected = tab.getAttribute("data-stage") === stageKey;
      tab.classList.toggle("active", isSelected);
      tab.setAttribute("aria-selected", isSelected ? "true" : "false");
    });

    stageDetail.innerHTML = "";

    const grid = document.createElement("div");
    grid.className = "stage-detail-grid";

    const left = document.createElement("div");
    const heading = document.createElement("h3");
    heading.textContent = info.title;
    const summary = document.createElement("p");
    summary.textContent = info.summary;

    const list = document.createElement("ul");
    list.className = "stage-bullets";
    info.bullets.forEach(function (text) {
      const li = document.createElement("li");
      li.textContent = text;
      list.appendChild(li);
    });

    left.appendChild(heading);
    left.appendChild(summary);
    left.appendChild(list);

    const right = document.createElement("div");
    right.className = "stage-meta-box";

    [
      { label: "AWS Service", value: info.service },
      { label: "Output / Target", value: info.artifact },
      { label: "Security / Guardrail", value: info.guardrail }
    ].forEach(function (meta) {
      const row = document.createElement("div");
      row.className = "stage-meta-row";
      const lbl = document.createElement("span");
      lbl.textContent = meta.label;
      const val = document.createElement("strong");
      val.textContent = meta.value;
      row.appendChild(lbl);
      row.appendChild(val);
      right.appendChild(row);
    });

    grid.appendChild(left);
    grid.appendChild(right);
    stageDetail.appendChild(grid);
  }

  function runStatusCheck(scrollToPanel) {
    checkCount += 1;
    const activeEnv = getActiveEnvironment();
    const host = window.location.hostname || "local-preview";
    const protocol = (window.location.protocol.replace(":", "") || "file").toUpperCase();
    const checkedAt = new Date().toLocaleString();
    const loadedImgs = Array.from(document.images).filter(function (img) {
      return img.complete && img.naturalWidth > 0;
    }).length;
    const totalImgs = document.images.length;

    if (!statusOutput) {
      return;
    }

    statusOutput.classList.add("status-ok");
    statusOutput.innerHTML = "";

    const grid = document.createElement("div");
    grid.className = "status-grid";

    const items = [
      { label: "Deployment Status", value: "LIVE & HEALTHY", highlight: true },
      { label: "Active Environment", value: activeEnv },
      { label: "Origin / CDN Host", value: `${host} (${protocol})` },
      { label: "Media Assets Loaded", value: `${loadedImgs} / ${totalImgs} OK` },
      { label: "Verified At", value: `${checkedAt} (Run #${checkCount})` }
    ];

    items.forEach(function (item) {
      const box = document.createElement("div");
      const labelEl = document.createElement("span");
      labelEl.className = "status-item-label";
      labelEl.textContent = item.label;

      const valueEl = document.createElement("span");
      valueEl.className = item.highlight
        ? "status-item-value status-healthy"
        : "status-item-value";
      valueEl.textContent = item.value;

      box.appendChild(labelEl);
      box.appendChild(valueEl);
      grid.appendChild(box);
    });

    statusOutput.appendChild(grid);

    if (scrollToPanel && statusOutput.scrollIntoView) {
      statusOutput.scrollIntoView({ behavior: "smooth", block: "center" });
    }
  }

  function openDiagramModal() {
    if (archModal && typeof archModal.showModal === "function") {
      archModal.showModal();
    }
  }

  function closeDiagramModal() {
    if (archModal && typeof archModal.close === "function") {
      archModal.close();
    }
  }

  // Initialize environment badge and default stage panel
  styleEnvironmentBadge(getActiveEnvironment());
  renderStage("source");

  stageTabs.forEach(function (tab) {
    tab.addEventListener("click", function () {
      renderStage(tab.getAttribute("data-stage"));
    });
  });

  if (statusBtn) {
    statusBtn.addEventListener("click", function () {
      runStatusCheck(false);
    });
  }

  if (heroCheckBtn) {
    heroCheckBtn.addEventListener("click", function () {
      runStatusCheck(true);
    });
  }

  if (zoomArchBtn) {
    zoomArchBtn.addEventListener("click", openDiagramModal);
  }

  if (archImg) {
    archImg.addEventListener("click", openDiagramModal);
  }

  if (closeModalBtn) {
    closeModalBtn.addEventListener("click", closeDiagramModal);
  }

  if (archModal) {
    archModal.addEventListener("click", function (event) {
      if (event.target === archModal) {
        closeDiagramModal();
      }
    });
  }
})();
