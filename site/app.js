// UC11 Static Website CI/CD — Interactive Status Check Script

(function () {
  const envBadge = document.getElementById("env-badge");
  const statusBtn = document.getElementById("status-btn");
  const statusOutput = document.getElementById("status-output");

  let checkCount = 0;

  // Read the active environment injected into #env-badge during CodeBuild
  function getActiveEnvironment() {
    if (!envBadge) {
      return "unknown";
    }
    return envBadge.textContent.trim();
  }

  // Apply color styling to the environment badge based on environment name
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

  // Build and display the live deployment verification summary
  function runStatusCheck() {
    checkCount += 1;
    const activeEnv = getActiveEnvironment();
    const host = window.location.hostname || "local-preview";
    const protocol = window.location.protocol.replace(":", "") || "file";
    const checkedAt = new Date().toLocaleString();

    if (!statusOutput) {
      return;
    }

    statusOutput.classList.add("status-ok");
    statusOutput.innerHTML = "";

    const grid = document.createElement("div");
    grid.className = "status-grid";

    const items = [
      { label: "Status", value: "LIVE & HEALTHY", highlight: true },
      { label: "Active Environment", value: activeEnv },
      { label: "Origin / Host", value: `${host} (${protocol.toUpperCase()})` },
      { label: "Last Checked", value: `${checkedAt} (#${checkCount})` }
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
  }

  // Initialize badge styling and wire up button click handler
  styleEnvironmentBadge(getActiveEnvironment());

  if (statusBtn) {
    statusBtn.addEventListener("click", runStatusCheck);
  }
})();

