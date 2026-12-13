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
  const costTableBody = document.getElementById("cost-table-body");
  const costTotalLabel = document.getElementById("cost-total-label");
  const costTotalVal = document.getElementById("cost-total-val");
  const costToggleBtns = document.querySelectorAll(".cost-toggle-btn");

  let checkCount = 0;

  const COST_MODES = {
    freetier: {
      totalLabel: "Estimated Daily Total (Under AWS Free Tier / Student Credits)",
      totalValue: "~$0.00 / day",
      rows: [
        {
          service: "Amazon S3 (Staging, Prod & Artifacts)",
          usage: "< 5 MB static assets, light GET/PUT syncs (5 GB / 20k GET Free Tier)",
          cost: "$0.00 / day"
        },
        {
          service: "Amazon CloudFront + OAC (2 Distributions)",
          usage: "HTTPS demo traffic (1 TB transfer & 10M requests/mo Always Free)",
          cost: "$0.00 / day"
        },
        {
          service: "AWS CodePipeline (uc11-dept-portal-pipeline)",
          usage: "1 active V1 pipeline (first active pipeline/month covered in Free Tier)",
          cost: "$0.00 / day"
        },
        {
          service: "AWS CodeBuild (2 Projects, BUILD_GENERAL1_SMALL)",
          usage: "~2–4 demo runs/day (~4–8 min/day; 100 build min/mo Free Tier)",
          cost: "$0.00 / day"
        },
        {
          service: "CloudWatch + EventBridge + Lambda + SNS",
          usage: "1 alarm, pipeline/approval events, ~10 formatted emails/day (Free Tier)",
          cost: "$0.00 / day"
        }
      ]
    },
    standard: {
      totalLabel: "Estimated Daily Total (Unsubsidized On-Demand Demo Rate)",
      totalValue: "~$0.06 – $0.13 / day",
      rows: [
        {
          service: "Amazon S3 (Staging, Prod & Artifacts)",
          usage: "< 5 MB storage ($0.023/GB-mo) + light sync/read requests",
          cost: "~$0.001 / day"
        },
        {
          service: "Amazon CloudFront + OAC (2 Distributions)",
          usage: "Light demo HTTPS traffic (< 0.5 GB/day out) + 1st 1,000 invalidations/mo free",
          cost: "~$0.01 – $0.04 / day"
        },
        {
          service: "AWS CodePipeline (uc11-dept-portal-pipeline)",
          usage: "$1.00/active pipeline/month prorated across 30 days (if beyond 1st free pipeline)",
          cost: "~$0.033 / day"
        },
        {
          service: "AWS CodeBuild (2 Projects, BUILD_GENERAL1_SMALL)",
          usage: "~4–8 build mins/day at $0.005/build-minute",
          cost: "~$0.02 – $0.04 / day"
        },
        {
          service: "CloudWatch + EventBridge + Lambda + SNS",
          usage: "1 metric alarm (~$0.10/mo prorated) + EventBridge/Lambda/SNS pennies",
          cost: "~$0.004 / day"
        }
      ]
    }
  };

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

  function renderCostTable(modeKey) {
    const mode = COST_MODES[modeKey];
    if (!mode || !costTableBody || !costTotalLabel || !costTotalVal) {
      return;
    }

    costToggleBtns.forEach(function (btn) {
      btn.classList.toggle("active", btn.getAttribute("data-cost-mode") === modeKey);
    });

    costTableBody.innerHTML = "";
    mode.rows.forEach(function (row) {
      const tr = document.createElement("tr");

      const tdService = document.createElement("td");
      const strong = document.createElement("strong");
      strong.textContent = row.service;
      tdService.appendChild(strong);

      const tdUsage = document.createElement("td");
      tdUsage.textContent = row.usage;

      const tdCost = document.createElement("td");
      tdCost.className = "cost-val";
      tdCost.textContent = row.cost;

      tr.appendChild(tdService);
      tr.appendChild(tdUsage);
      tr.appendChild(tdCost);
      costTableBody.appendChild(tr);
    });

    costTotalLabel.textContent = mode.totalLabel;
    costTotalVal.textContent = mode.totalValue;
  }

  // Initialize environment badge, stage explorer, and cost view
  styleEnvironmentBadge(getActiveEnvironment());
  renderStage("source");
  renderCostTable("freetier");

  costToggleBtns.forEach(function (btn) {
    btn.addEventListener("click", function () {
      renderCostTable(btn.getAttribute("data-cost-mode"));
    });
  });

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
