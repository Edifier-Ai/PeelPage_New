/** @type {import('tailwindcss').Config} */
module.exports = {
  content: ["./app/**/*.{ts,tsx}", "./components/**/*.{ts,tsx}"],
  theme: {
    extend: {
      colors: {
        canvas: "#FAF7F2",
        surface: "#FFFFFF",
        elevated: "#F3EDE3",
        ink: "#3B332F",
        mute: "#7E726B",
        faint: "#B2A79F",
        line: "#E8DFD3",
        lavender: "#9B8CC4",
        coral: "#E08E7E",
        sage: "#8FB399",
      },
      borderRadius: {
        card: "20px",
      },
    },
  },
  plugins: [],
};
