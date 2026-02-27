const app = document.getElementById("app");
const closeButton = document.getElementById("close");
const towButton = document.getElementById("tow");
const releaseButton = document.getElementById("release");

const sendNui = async (route, payload = {}) => {
    await fetch(`https://${GetParentResourceName()}/${route}`, {
        method: "POST",
        headers: { "Content-Type": "application/json; charset=UTF-8" },
        body: JSON.stringify(payload)
    });
};

const closeUi = () => {
    app.classList.add("hidden");
    app.style.display = "none";
    sendNui("close");
};

window.addEventListener("message", (event) => {
    const data = event.data;

    if (!data || !data.action) {
        return;
    }

    if (data.action === "open") {
        app.classList.remove("hidden");
        app.style.display = "flex";
    }

    if (data.action === "close") {
        app.classList.add("hidden");
        app.style.display = "none";
    }
});

document.addEventListener("keydown", (event) => {
    if (event.key === "Escape") {
        closeUi();
    }
});

closeButton.addEventListener("click", closeUi);
towButton.addEventListener("click", () => sendNui("action", { action: "tow" }));
releaseButton.addEventListener("click", () => sendNui("action", { action: "release" }));
